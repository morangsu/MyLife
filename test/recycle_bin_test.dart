import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/credit/data/credit_repository.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/recycle_bin/data/recycle_bin_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late CreditRepository credit;
  late TodoRepository todo;
  late JournalRepository journal;
  late RecycleBinRepository trash;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    credit = CreditRepository(db, clock);
    todo = TodoRepository(db, clock, tags);
    journal = JournalRepository(db, clock, tags);
    trash = RecycleBinRepository(db, clock);
  });

  tearDown(() async => db.close());

  test('统一回收站：列出各类软删除条目并恢复', () async {
    final txnId = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: '午饭');
    final todoId = await todo.create(title: '整理房间');
    final jid = await journal.saveForDate(date: '2026-12-18', content: '今天不错');
    final cardId = await credit.createCard(bankName: '招商银行', nickname: '招行', billingDay: 5, dueDay: 25);
    final bill = (await credit.ensureBillForMonth(cardId, '2026-12'))!;

    await ledger.softDeleteTransaction(txnId);
    await todo.archive(todoId);
    await journal.softDelete(jid);
    await credit.softDeleteBill(bill.id);
    await credit.softDeleteCard(cardId);

    final entries = await trash.listAll();
    expect(entries.map((e) => e.type).toSet(), {'transaction', 'todo', 'journal', 'credit_card_bill', 'credit_card'});
    expect(entries, hasLength(5));

    await trash.restore('transaction', txnId);
    await trash.restore('credit_card', cardId);
    expect((await ledger.getById(txnId))!.deletedAt, isNull);
    expect((await credit.getCard(cardId))!.deletedAt, isNull);
    expect((await trash.listAll()), hasLength(3));
  });

  test('彻底删除流水：清理附属表/embedding/audit，断开循环外键', () async {
    final exp = await ledger.createTransaction(kind: 'expense', amountCents: 5000, occurredAt: clock.now());
    final refund = await ledger.createRefund(originalId: exp, amountCents: 1000, occurredAt: clock.now());
    final cardId = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
    final bill = (await credit.ensureBillForMonth(cardId, '2026-12'))!;
    final payTxn = await credit.payBill(billId: bill.id, amountCents: 2000, occurredAt: clock.now());
    await ledger.softDeleteTransaction(exp);
    await ledger.softDeleteTransaction(refund);

    await trash.purge('transaction', exp);
    expect(await ledger.getById(exp), isNull);
    expect((await ledger.getById(refund))!.refundOfId, isNull);

    // 物理删除还款流水后：账单 repayment_txn_id 置 NULL（RFC-025）
    await trash.purge('transaction', payTxn);
    final billAfter = (await credit.getBill(bill.id))!;
    expect(billAfter.repaymentTxnId, isNull);
  });

  test('彻底删除卡片：连带彻底删除账单并清空流水的账单关联', () async {
    final cardId = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
    final bill = (await credit.ensureBillForMonth(cardId, '2026-12'))!;
    final payTxn = await credit.payBill(billId: bill.id, amountCents: 2000, occurredAt: clock.now());
    await credit.softDeleteBill(bill.id);
    await credit.softDeleteCard(cardId);

    await trash.purge('credit_card', cardId);
    expect(await credit.getCard(cardId), isNull);
    expect(await credit.getBill(bill.id), isNull);
    expect((await ledger.getById(payTxn))!.creditCardBillId, isNull);
  });

  test('日记恢复冲突：同日已有活跃日记时拒绝恢复', () async {
    final old = await journal.saveForDate(date: '2026-12-18', content: '旧的');
    await journal.softDelete(old);
    // 直接插入同日另一条活跃日记（模拟同日后新建），恢复旧日记应因部分唯一索引冲突被拒绝
    final now = clock.now().millisecondsSinceEpoch;
    await db.into(db.journals).insert(JournalsCompanion.insert(
          localDate: '2026-12-18',
          content: '新的',
          createdAt: now,
          updatedAt: now,
        ));
    await expectLater(trash.restore('journal', old), throwsStateError);
    expect((await journal.getByDate('2026-12-18'))!.content, '新的');
  });

  test('purgeAll 清空回收站', () async {
    final a = await todo.create(title: 'a');
    final b = await todo.create(title: 'b');
    await todo.archive(a);
    await todo.archive(b);
    final n = await trash.purgeAll();
    expect(n, 2);
    expect(await trash.listAll(), isEmpty);
  });
}
