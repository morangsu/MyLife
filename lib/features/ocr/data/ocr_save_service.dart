import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/security/local_media_cipher.dart';
import '../../ledger/data/ledger_repository.dart';
part 'ocr_save_service_operations.dart';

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
  Future<String?> fileSha256(String? path) => OcrSaveOperations(this).fileSha256Impl(path);
  Future<List<DuplicateCandidate>> findDuplicates({required int amountCents, required String localDate, String? merchant, String? invoiceNo, String? imagePath, String? imageSha256}) => OcrSaveOperations(this).findDuplicatesImpl(amountCents: amountCents, localDate: localDate, merchant: merchant, invoiceNo: invoiceNo, imagePath: imagePath, imageSha256: imageSha256);
  Future<Directory> _docsDir() => OcrSaveOperations(this).docsDirImpl();
  Future<String?> _storeImage(String? sourcePath) => OcrSaveOperations(this).storeImageImpl(sourcePath);
  Future<int> saveReceipt({required int amountCents, required String localDate, String? merchant, String? invoiceNo, String? imageSourcePath, int? categoryId}) => OcrSaveOperations(this).saveReceiptImpl(amountCents: amountCents, localDate: localDate, merchant: merchant, invoiceNo: invoiceNo, imageSourcePath: imageSourcePath, categoryId: categoryId);
}
