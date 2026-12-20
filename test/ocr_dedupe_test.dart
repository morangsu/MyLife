import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/security/local_media_cipher.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/ocr/data/ocr_save_service.dart';

void main() {
  group('normalizeMerchant', () {
    test('去空白/标点/后缀并小写', () {
      expect(OcrSaveService.normalizeMerchant(' 某某超市有限公司 '), '某某');
      expect(OcrSaveService.normalizeMerchant('某某超市'), '某某');
      expect(OcrSaveService.normalizeMerchant('ABC 咖啡店！'), 'abc咖啡');
      expect(OcrSaveService.normalizeMerchant('   '), isNull);
      expect(OcrSaveService.normalizeMerchant(null), isNull);
    });
  });

  group('OcrSaveService 查重增强', () {
    late AppDatabase db;
    late FakeClock clock;
    late LedgerRepository ledger;
    late Directory tmp;
    late OcrSaveService ocr;
    late LocalMediaCipher cipher;

    setUp(() async {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 13));
      ledger = LedgerRepository(db, clock, TagService(db));
      tmp = await Directory.systemTemp.createTemp('mylife_ocr_dedupe_');
      cipher = LocalMediaCipher(MemoryStringStore());
      ocr = OcrSaveService(db: db, clock: clock, ledger: ledger, docsDirProvider: () async => tmp, mediaCipher: cipher);
    });

    tearDown(() async {
      await db.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    Future<File> img(String name, List<int> bytes) async {
      final f = File('${tmp.path}/$name');
      await f.writeAsBytes(bytes);
      return f;
    }

    test('saveReceipt 存图片哈希与 images/ 相对路径（新增 invoices 附属行）', () async {
      final bytes = List<int>.generate(64, (i) => i);
      final f = await img('a.jpg', bytes);
      final id = await ocr.saveReceipt(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆', invoiceNo: 'INV-1', imageSourcePath: f.path);
      final inv = (await db.select(db.invoices).get()).single;
      expect(inv.transactionId, id);
      expect(inv.invoiceNo, 'INV-1');
      expect(inv.imageSha256, sha256.convert(bytes).toString());
      expect(inv.imagePath, startsWith('images/ocr_'));
      expect(inv.imagePath, endsWith('.enc'));
      final saved = File('${tmp.path}/${inv.imagePath}');
      expect(saved.existsSync(), isTrue);
      final stored = saved.readAsBytesSync();
      expect(LocalMediaCipher.isEncryptedContainer(stored), isTrue);
      expect(stored, isNot(bytes));
      expect(await cipher.decryptBytes(stored), bytes);
    });

    test('同图片哈希（不同金额/日期/发票号）→ 同一张票据图片', () async {
      final bytes = List<int>.generate(32, (i) => i * 3);
      final a = await img('a.png', bytes);
      final b = await img('b.png', bytes);
      final id = await ocr.saveReceipt(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆', invoiceNo: 'INV-1', imageSourcePath: a.path);
      final dups = await ocr.findDuplicates(amountCents: 9999, localDate: '2026-12-19', merchant: '别的店', invoiceNo: 'INV-2', imagePath: b.path);
      expect(dups, hasLength(1));
      expect(dups.single.id, id);
      expect(dups.single.reason, '同一张票据图片');
    });

    test('同发票号（大小写/空白不敏感，不同金额/日期）→ 发票号相同', () async {
      final id = await ocr.saveReceipt(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆', invoiceNo: 'INV-1');
      final dups = await ocr.findDuplicates(amountCents: 5000, localDate: '2026-12-17', merchant: '另一家', invoiceNo: ' inv-1 ');
      expect(dups, hasLength(1));
      expect(dups.single.id, id);
      expect(dups.single.reason, '发票号相同');
    });

    test('商户归一化 + 金额 + 日期相同 → 命中；商户不同 → 不误报', () async {
      final id = await ocr.saveReceipt(amountCents: 3550, localDate: '2026-12-18', merchant: '某某超市有限公司');
      final hit = await ocr.findDuplicates(amountCents: 3550, localDate: '2026-12-18', merchant: ' 某某超市 ');
      expect(hit, hasLength(1));
      expect(hit.single.id, id);
      expect(hit.single.reason, '商户 + 金额 + 日期相同');
      final miss = await ocr.findDuplicates(amountCents: 3550, localDate: '2026-12-18', merchant: '另一家超市');
      expect(miss, isEmpty);
      final missDate = await ocr.findDuplicates(amountCents: 3550, localDate: '2026-12-19', merchant: '某某超市');
      expect(missDate, isEmpty);
    });

    test('未提供商户与发票号 → 回退旧行为 金额 + 日期相同', () async {
      final id = await ocr.saveReceipt(amountCents: 3550, localDate: '2026-12-18', merchant: '某某超市');
      final dups = await ocr.findDuplicates(amountCents: 3550, localDate: '2026-12-18');
      expect(dups, hasLength(1));
      expect(dups.single.id, id);
      expect(dups.single.reason, '金额 + 日期相同');
    });

    test('软删流水不再命中', () async {
      final id = await ocr.saveReceipt(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆', invoiceNo: 'INV-9');
      await ledger.softDeleteTransaction(id);
      expect(await ocr.findDuplicates(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆', invoiceNo: 'INV-9'), isEmpty);
    });
  });
}
