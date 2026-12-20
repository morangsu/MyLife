import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/ocr/data/ocr_result.dart';
import 'package:my_life/features/ocr/data/ocr_save_service.dart';
import 'package:my_life/features/ocr/domain/receipt_parser.dart';

void main() {
  group('ReceiptParser', () {
    test('完整票据：金额/日期/商户/发票号/税号', () {
      const text = '''
某某超市有限公司
小票
2026-12-18 13:45
矿泉水 2.00
饼干 12.50
合计 ¥1,280.50
发票号码: 12345678
纳税人识别号: 91110000MA01ABCD2X
''';
      final f = ReceiptParser.parse(text);
      expect(f.amountCents, 128050);
      expect(f.localDate, '2026-12-18');
      expect(f.merchant, '某某超市有限公司');
      expect(f.invoiceNo, '12345678');
      expect(f.taxNo, '91110000MA01ABCD2X');
      expect(f.isEmpty, isFalse);
    });

    test('中文日期与整数金额（实付 RMB 88）', () {
      final f = ReceiptParser.parse('咖啡店\n2026年12月5日\n实付 RMB 88');
      expect(f.localDate, '2026-12-05');
      expect(f.amountCents, 8800);
      expect(f.merchant, '咖啡店');
    });

    test('多个标签金额取最大（合计优先于小计）', () {
      final f = ReceiptParser.parse('小计 80.00\n合计 100.00\n应付 ¥95.00');
      expect(f.amountCents, 10000);
    });

    test('超 2 位小数的金额被忽略，不做四舍五入', () {
      final f = ReceiptParser.parse('合计 12.345');
      expect(f.amountCents, isNull);
    });

    test('无关键词时取第一个非金额/非日期的文本行作为商户', () {
      final f = ReceiptParser.parse('欢迎光临\n张三小店\n2026-12-18\n合计 30.00');
      expect(f.merchant, '张三小店');
      expect(f.amountCents, 3000);
    });

    test('空文本 → 全 null', () {
      final f = ReceiptParser.parse('   ');
      expect(f.isEmpty, isTrue);
      expect(f.amountCents, isNull);
      expect(f.localDate, isNull);
      expect(f.merchant, isNull);
      expect(f.invoiceNo, isNull);
    });

    test('非法的月/日不产出日期', () {
      final f = ReceiptParser.parse('合计 10.00\n2026-13-45');
      expect(f.localDate, isNull);
      expect(f.amountCents, 1000);
    });
  });

  group('OcrResult', () {
    OcrBlock b(String text, double y, double x, {double conf = 0.95}) =>
        OcrBlock(text: text, confidence: conf, left: x, top: y, right: x + 20, bottom: y + 10);

    test('readingOrder：先按行（上→下），行内左→右', () {
      final ordered = OcrResult.readingOrder([
        b('右', 10, 100),
        b('下', 40, 10),
        b('左', 10, 10),
      ]);
      expect(ordered.map((e) => e.text).toList(), ['左', '右', '下']);
    });

    test('outcomeOf：空→noText；全低置信度→partial；有高置信度→success', () {
      expect(OcrResult.outcomeOf(const []), OcrOutcome.noText);
      expect(OcrResult.outcomeOf([b('a', 0, 0, conf: 0.5)]), OcrOutcome.partial);
      expect(OcrResult.outcomeOf([b('a', 0, 0, conf: 0.95)]), OcrOutcome.success);
    });

    test('OcrResult.text 拼接识别行', () {
      final r = OcrResult(blocks: [b('第一行', 0, 0), b('第二行', 30, 0)], outcome: OcrOutcome.success);
      expect(r.text, '第一行\n第二行');
      expect(r.ok, isTrue);
    });
  });

  group('OcrSaveService', () {
    late AppDatabase db;
    late FakeClock clock;
    late LedgerRepository ledger;
    late OcrSaveService ocr;

    setUp(() {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 13));
      final tags = TagService(db);
      ledger = LedgerRepository(db, clock, tags);
      ocr = OcrSaveService(db: db, clock: clock, ledger: ledger);
    });

    tearDown(() async => db.close());

    test('saveReceipt 有发票号 → source=ocr、subtype=invoice + invoices 行', () async {
      final id = await ocr.saveReceipt(
        amountCents: 128050,
        localDate: '2026-12-18',
        merchant: '某某超市有限公司',
        invoiceNo: '12345678',
      );
      final txn = (await ledger.getById(id))!;
      expect(txn.kind, 'expense');
      expect(txn.subtype, 'invoice');
      expect(txn.amountCents, 128050);
      expect(txn.source, 'ocr');
      expect(txn.note, '某某超市有限公司');
      expect(txn.localDate, '2026-12-18');
      final inv = (await db.select(db.invoices).get()).single;
      expect(inv.transactionId, id);
      expect(inv.invoiceNo, '12345678');
      expect(inv.seller, '某某超市有限公司');
      expect(inv.imagePath, isNull);
    });

    test('saveReceipt 无发票号 → subtype=plain，无 invoices 行', () async {
      final id = await ocr.saveReceipt(amountCents: 3000, localDate: '2026-12-18', merchant: '面馆');
      expect((await ledger.getById(id))!.subtype, 'plain');
      expect(await db.select(db.invoices).get(), isEmpty);
    });

    test('findDuplicates：同金额 + 同日期 活跃支出命中；金额/日期/删除后不命中', () async {
      final id = await ledger.createTransaction(
        kind: 'expense',
        amountCents: 128050,
        occurredAt: DateTime(2026, 12, 18, 12),
        note: '超市',
      );
      var dups = await ocr.findDuplicates(amountCents: 128050, localDate: '2026-12-18');
      expect(dups, hasLength(1));
      expect(dups.first.id, id);
      expect(dups.first.title, '超市');

      expect(await ocr.findDuplicates(amountCents: 128051, localDate: '2026-12-18'), isEmpty);
      expect(await ocr.findDuplicates(amountCents: 128050, localDate: '2026-12-17'), isEmpty);
      // 收入不计入重复提示（只看支出）
      await ledger.createTransaction(kind: 'income', amountCents: 500, occurredAt: DateTime(2026, 12, 18, 12));
      expect(await ocr.findDuplicates(amountCents: 500, localDate: '2026-12-18'), isEmpty);

      await ledger.softDeleteTransaction(id);
      dups = await ocr.findDuplicates(amountCents: 128050, localDate: '2026-12-18');
      expect(dups, isEmpty);
    });
  });
}
