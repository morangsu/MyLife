import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/invoice/data/invoice_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late InvoiceRepository invoices;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    invoices = InvoiceRepository(db: db, ledger: ledger);
  });

  tearDown(() async => db.close());

  Future<int> createInvoiceTxn({int amountCents = 12800, String? note = '办公用品'}) {
    return ledger.createTransaction(kind: 'expense', subtype: 'invoice', amountCents: amountCents, occurredAt: clock.now(), note: note);
  }

  test('watchAll：join 流水金额/日期，按流水 id 倒序；title 回退（销售方 > 发票号 > 发票）', () async {
    final a = await createInvoiceTxn(amountCents: 12800, note: '办公用品');
    await db.into(db.invoices).insert(InvoicesCompanion.insert(
          transactionId: Value(a),
          invoiceNo: const Value('FP-001'),
          seller: const Value('某文具店'),
          buyer: const Value('我司'),
          taxAmountCents: const Value(1200),
          imagePath: const Value('images/x.jpg'),
        ));
    final b = await createInvoiceTxn(amountCents: 500, note: null);
    await db.into(db.invoices).insert(InvoicesCompanion.insert(transactionId: Value(b), invoiceNo: const Value('FP-002')));
    final c = await createInvoiceTxn(amountCents: 300, note: null);
    await db.into(db.invoices).insert(InvoicesCompanion.insert(transactionId: Value(c)));

    final list = await invoices.watchAll().first;
    expect(list.map((v) => v.transactionId).toList(), [c, b, a]);

    final va = list.firstWhere((v) => v.transactionId == a);
    expect(va.title, '某文具店');
    expect(va.invoiceNo, 'FP-001');
    expect(va.buyer, '我司');
    expect(va.taxAmountCents, 1200);
    expect(va.imagePath, 'images/x.jpg');
    expect(va.amountCents, 12800);
    expect(va.localDate, '2026-12-18');
    expect(va.note, '办公用品');

    expect(list.firstWhere((v) => v.transactionId == b).title, 'FP-002');
    expect(list.firstWhere((v) => v.transactionId == c).title, '发票');
  });

  test('getByTransaction：命中返回、未知 id 返回 null、流水软删后返回 null', () async {
    final id = await createInvoiceTxn();
    await db.into(db.invoices).insert(InvoicesCompanion.insert(transactionId: Value(id), invoiceNo: const Value('FP-9')));
    expect((await invoices.getByTransaction(id))!.invoiceNo, 'FP-9');
    expect(await invoices.getByTransaction(9999), isNull);
    await invoices.remove(id);
    expect(await invoices.getByTransaction(id), isNull);
  });

  test('update：去空白/空串存 null；税额清空；负数与不存在拒绝', () async {
    final id = await createInvoiceTxn();
    await db.into(db.invoices).insert(InvoicesCompanion.insert(transactionId: Value(id), invoiceNo: const Value('FP-1'), seller: const Value('旧销售方')));
    await invoices.update(id, invoiceNo: ' FP-9 ', seller: '   ', buyer: '买方A', taxAmountCents: 500, imagePath: 'p.jpg');
    var v = (await invoices.getByTransaction(id))!;
    expect(v.invoiceNo, 'FP-9');
    expect(v.seller, isNull);
    expect(v.buyer, '买方A');
    expect(v.taxAmountCents, 500);
    expect(v.imagePath, 'p.jpg');

    await invoices.update(id, clearTax: true, buyer: '买方B');
    v = (await invoices.getByTransaction(id))!;
    expect(v.taxAmountCents, isNull);
    expect(v.buyer, '买方B');

    await expectLater(invoices.update(id, taxAmountCents: -1), throwsArgumentError);
    await expectLater(invoices.update(424242, invoiceNo: 'x'), throwsStateError);
  });

  test('remove：软删流水进回收站，附属发票行保留，列表排除', () async {
    final id = await createInvoiceTxn();
    await db.into(db.invoices).insert(InvoicesCompanion.insert(transactionId: Value(id), invoiceNo: const Value('FP-3')));
    await invoices.remove(id);
    expect((await ledger.getById(id))!.deletedAt, isNotNull);
    expect(await db.select(db.invoices).get(), hasLength(1));
    expect(await invoices.watchAll().first, isEmpty);
  });
}
