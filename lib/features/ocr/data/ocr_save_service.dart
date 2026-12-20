import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/security/local_media_cipher.dart';
import '../../ledger/data/ledger_repository.dart';

class DuplicateCandidate {
  final int id;
  final String title;
  final int amountCents;
  final String localDate;

  /// 命中原因：同一张票据图片 / 发票号相同 / 商户 + 金额 + 日期相同 / 金额 + 日期相同（无商户与发票号时的回退）。
  final String reason;

  const DuplicateCandidate({
    required this.id,
    required this.title,
    required this.amountCents,
    required this.localDate,
    this.reason = '金额 + 日期相同',
  });
}

/// OCR 票据成账（§6.2）：本地提取结果映射为 transaction（source=ocr）+ 发票附属表。
/// 重复检测（优化 1）：图片 SHA-256 优先，其次发票号，再按「商户归一化 + 金额 + 日期」；
/// 未提供商户与发票号时回退旧行为「金额 + 日期」。
class OcrSaveService {
  final AppDatabase db;
  final Clock clock;
  final LedgerRepository ledger;

  /// 测试可注入的文档目录（默认 path_provider 的应用文档目录）。
  final Future<Directory> Function()? docsDirProvider;

  /// Round 36：新保存的票据图片用设备密钥 AES-256-GCM 加密落盘（images/*.enc）。
  final LocalMediaCipher mediaCipher;

  OcrSaveService({required this.db, required this.clock, required this.ledger, this.docsDirProvider, LocalMediaCipher? mediaCipher})
      : mediaCipher = mediaCipher ?? LocalMediaCipher();

  static final RegExp _punct = RegExp(r'''[\s\-_.,，。、:：;；!！?？()（）\[\]【】{}“”'‘’/\\]+''');
  static const List<String> _merchantSuffixes = [
    '有限责任公司',
    '股份有限公司',
    '有限公司',
    '公司',
    '超级市场',
    '超市',
    '便利店',
    '商店',
    '门店',
    '店铺',
    '店',
    '市场',
    '商场',
    '广场',
    '中心',
  ];

  /// 商户归一化：去空白/标点、小写、去常见企业/门店后缀；结果为空时回退纯规范化文本。
  static String? normalizeMerchant(String? raw) {
    if (raw == null) return null;
    var s = raw.trim().toLowerCase().replaceAll(_punct, '');
    if (s.isEmpty) return null;
    final base = s;
    var changed = true;
    while (changed) {
      changed = false;
      for (final suf in _merchantSuffixes) {
        if (s.length > suf.length && s.endsWith(suf)) {
          s = s.substring(0, s.length - suf.length);
          changed = true;
          break;
        }
      }
    }
    return s.isEmpty ? base : s;
  }

  /// 计算文件内容 SHA-256（十六进制）；文件不存在/不可读返回 null。
  Future<String?> fileSha256(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      return sha256.convert(await f.readAsBytes()).toString();
    } catch (_) {
      return null;
    }
  }

  Future<List<DuplicateCandidate>> findDuplicates({
    required int amountCents,
    required String localDate,
    String? merchant,
    String? invoiceNo,
    String? imagePath,
    String? imageSha256,
  }) async {
    final hash = imageSha256 ?? await fileSha256(imagePath);
    final normMerchant = normalizeMerchant(merchant);
    final normInvoice = (invoiceNo ?? '').trim().toLowerCase();

    // 活跃支出候选：同金额 + 同日期；再并入「发票号相同」或「图片哈希相同」的活跃支出。
    final sameAmountDate = await (db.select(db.transactions)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.kind.equals('expense') &
              t.amountCents.equals(amountCents) &
              t.localDate.equals(localDate)))
        .get();
    final invoiceRows = await db.select(db.invoices).get();
    final invByTxn = <int, Invoice>{for (final i in invoiceRows) i.transactionId: i};
    final extraIds = <int>{};
    for (final i in invoiceRows) {
      if (normInvoice.isNotEmpty && (i.invoiceNo ?? '').trim().toLowerCase() == normInvoice) {
        extraIds.add(i.transactionId);
      }
      if (hash != null && hash.isNotEmpty && i.imageSha256 == hash) {
        extraIds.add(i.transactionId);
      }
    }
    final candidates = <int, Transaction>{for (final t in sameAmountDate) t.id: t};
    if (extraIds.isNotEmpty) {
      final extras = await (db.select(db.transactions)
            ..where((t) => t.deletedAt.isNull() & t.kind.equals('expense') & t.id.isIn(extraIds)))
          .get();
      for (final t in extras) {
        candidates[t.id] = t;
      }
    }

    final out = <DuplicateCandidate>[];
    for (final t in candidates.values) {
      final inv = invByTxn[t.id];
      String? reason;
      if (hash != null && hash.isNotEmpty && inv?.imageSha256 == hash) {
        reason = '同一张票据图片';
      } else if (normInvoice.isNotEmpty && (inv?.invoiceNo ?? '').trim().toLowerCase() == normInvoice) {
        reason = '发票号相同';
      } else if (normMerchant != null) {
        final candSeller = normalizeMerchant(inv?.seller) ?? normalizeMerchant(t.note);
        if (candSeller != null && candSeller == normMerchant) reason = '商户 + 金额 + 日期相同';
      } else if (normInvoice.isEmpty) {
        if (t.amountCents == amountCents && t.localDate == localDate) reason = '金额 + 日期相同';
      }
      if (reason == null) continue;
      out.add(DuplicateCandidate(
        id: t.id,
        title: t.note?.isNotEmpty == true ? t.note! : '支出',
        amountCents: t.amountCents,
        localDate: t.localDate,
        reason: reason,
      ));
    }
    return out;
  }

  Future<Directory> _docsDir() async => docsDirProvider != null ? docsDirProvider!() : getApplicationDocumentsDirectory();

  Future<String?> _storeImage(String? sourcePath) async {
    if (sourcePath == null || sourcePath.isEmpty) return null;
    try {
      final base = await _docsDir();
      final dir = Directory('${base.path}/images');
      if (!await dir.exists()) await dir.create(recursive: true);
      final ext = sourcePath.lastIndexOf('.') > sourcePath.lastIndexOf('/')
          ? sourcePath.substring(sourcePath.lastIndexOf('.'))
          : '.jpg';
      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final encrypted = await mediaCipher.encryptBytes(await source.readAsBytes());
      final name = 'ocr_${clock.now().millisecondsSinceEpoch}$ext.enc';
      await File('${dir.path}/$name').writeAsBytes(encrypted, flush: true);
      return 'images/$name'; // 加密后的 App 私有相对路径（§10.1）
    } catch (_) {
      return null;
    }
  }

  Future<int> saveReceipt({
    required int amountCents,
    required String localDate,
    String? merchant,
    String? invoiceNo,
    String? imageSourcePath,
    int? categoryId,
  }) async {
    final d = parseLocalDate(localDate);
    final occurredAt = DateTime(d.year, d.month, d.day, 12);
    final imageSha256 = await fileSha256(imageSourcePath);
    final imagePath = await _storeImage(imageSourcePath);
    final hasInvoice = invoiceNo != null && invoiceNo.trim().isNotEmpty;
    final id = await ledger.createTransaction(
      kind: 'expense',
      subtype: hasInvoice ? 'invoice' : 'plain',
      amountCents: amountCents,
      occurredAt: occurredAt,
      categoryId: categoryId,
      note: merchant,
      source: 'ocr',
    );
    if (hasInvoice || imagePath != null || imageSha256 != null) {
      await db.into(db.invoices).insert(InvoicesCompanion.insert(
            transactionId: Value(id),
            invoiceNo: Value(hasInvoice ? invoiceNo.trim() : null),
            seller: Value(merchant),
            imagePath: Value(imagePath),
            imageSha256: Value(imageSha256),
          ));
    }
    return id;
  }
}
