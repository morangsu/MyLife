import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/credit/data/credit_repository.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/repayment/data/repayment_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late RepaymentRepository repayment;
  late TodoRepository todo;
  late JournalRepository journal;
  late CreditRepository credit;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    repayment = RepaymentRepository(db, clock);
    todo = TodoRepository(db, clock, tags);
    journal = JournalRepository(db, clock, tags);
    credit = CreditRepository(db, clock);
  });

  tearDown(() async {
    await db.close();
  });

  group('LedgerRepository', () {
    test('支出/收入汇总，transfer 排除', () async {
      final exp = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      await ledger.createTransaction(kind: 'income', amountCents: 500, occurredAt: clock.now());
      final before = await ledger.summaryForMonth('2026-12');
      expect(before.expenseCents, 3000);
      expect(before.incomeCents, 500);
      expect(before.balanceCents, -2500);

      await ledger.createTransaction(kind: 'transfer', subtype: 'credit_card_repayment', amountCents: 5000, occurredAt: clock.now());
      final after = await ledger.summaryForMonth('2026-12');
      expect(after.expenseCents, 3000);
      expect(after.incomeCents, 500);
      expect(await ledger.creditCardRepaymentTotal('2026-12'), 5000);

      final txn = await ledger.getById(exp);
      expect(txn!.kind, 'expense');
    });

    test('还款流水必须是 transfer', () async {
      expect(
        () => ledger.createTransaction(kind: 'expense', subtype: 'credit_card_repayment', amountCents: 100, occurredAt: clock.now()),
        throwsArgumentError,
      );
    });

    test('金额非法拒绝（0/负数/超上限）', () async {
      expect(() => ledger.createTransaction(kind: 'expense', amountCents: 0, occurredAt: clock.now()), throwsArgumentError);
      expect(() => ledger.createTransaction(kind: 'expense', amountCents: -1, occurredAt: clock.now()), throwsArgumentError);
      expect(() => ledger.createTransaction(kind: 'expense', amountCents: 1000000000001, occurredAt: clock.now()), throwsArgumentError);
    });

    test('退款：独立 income + refund_of_id；超额拒绝；预算不冲减', () async {
      await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 5000);
      final exp = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      await ledger.createRefund(originalId: exp, amountCents: 1000, occurredAt: clock.now());
      final s = await ledger.summaryForMonth('2026-12');
      expect(s.expenseCents, 3000);
      expect(s.incomeCents, 1000);
      expect(s.refundCents, 1000);
      expect(s.netExpenseCents, 2000);
      expect(await ledger.refundedTotal(exp), 1000);
      // 预算只看 expense，不冲减
      expect(await ledger.spentForCategory('2026-12', 0), 3000);

      expect(() => ledger.createRefund(originalId: exp, amountCents: 2500, occurredAt: clock.now()), throwsStateError);
      expect(await ledger.refundedTotal(exp), 1000);
    });

    test('只能对支出退款', () async {
      final inc = await ledger.createTransaction(kind: 'income', amountCents: 500, occurredAt: clock.now());
      expect(() => ledger.createRefund(originalId: inc, amountCents: 100, occurredAt: clock.now()), throwsStateError);
    });

    test('预算去抖：接近 80% / 超支各一次；改上限重置', () async {
      await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 10000);
      await ledger.createTransaction(kind: 'expense', amountCents: 8000, occurredAt: clock.now());
      var alert = (await db.select(db.budgetAlerts).getSingle());
      expect(alert.nearNotified, isNotNull);
      expect(alert.overNotified, isNull);

      await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      alert = (await db.select(db.budgetAlerts).getSingle());
      expect(alert.overNotified, isNotNull);

      // 修改上限：去抖标记重置并当场重新判断
      await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 10000);
      alert = (await db.select(db.budgetAlerts).getSingle());
      expect(alert.nearNotified, isNotNull);
      expect(alert.overNotified, isNotNull);
    });

    test('预算校验：分类必须存在、上限必须 > 0', () async {
      expect(() => ledger.upsertBudget(month: '2026-12', categoryId: 999, limitCents: 100), throwsArgumentError);
      expect(() => ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 0), throwsArgumentError);
    });

    test('标签双写 / 重命名 / 删除', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 100, occurredAt: clock.now(), tags: ['日常', '午饭']);
      expect(await tags.allNames(), containsAll(['日常', '午饭']));
      await tags.rename('日常', '生活');
      var txn = await ledger.getById(id);
      expect(TagService.decode(txn!.tagsJson), containsAll(['生活', '午饭']));
      expect(await tags.allNames(), containsAll(['生活', '午饭']));
      expect(await tags.allNames(), isNot(contains('日常')));
      await tags.remove('午饭');
      txn = await ledger.getById(id);
      expect(TagService.decode(txn!.tagsJson), ['生活']);
      expect(await tags.allNames(), isNot(contains('午饭')));
    });

    test('分类归档：不再出现在活跃列表，历史记录保留', () async {
      final cid = await ledger.addCategory('餐饮');
      await ledger.createTransaction(kind: 'expense', amountCents: 100, occurredAt: clock.now(), categoryId: cid);
      await ledger.archiveCategory(cid);
      final active = await ledger.watchCategories().first;
      expect(active.where((c) => c.id == cid), isEmpty);
      final all = await ledger.watchCategories(includeArchived: true).first;
      expect(all.where((c) => c.id == cid), hasLength(1));
      final txns = await ledger.watchMonth('2026-12').first;
      expect(txns.first.categoryId, cid);
    });

    test('软删除后汇总不再计入', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      await ledger.softDeleteTransaction(id);
      final s = await ledger.summaryForMonth('2026-12');
      expect(s.expenseCents, 0);
      await ledger.restoreTransaction(id);
      expect((await ledger.summaryForMonth('2026-12')).expenseCents, 3000);
    });
  });

  group('RepaymentRepository', () {
    test('by_uses 余数分配：1 分 / 3 次', () async {
      final txn = await ledger.createTransaction(kind: 'expense', amountCents: 1, occurredAt: clock.now());
      await repayment.create(transactionId: txn, mode: 'by_uses', expectedUses: 3, startDate: '2026-12-01');
      await repayment.checkIn(txn);
      var v = (await repayment.getView(txn))!;
      expect(v.progress(clock.now()).cumulativeCents, 1);
      expect(v.progress(clock.now()).remainingCents, 0);
      await repayment.checkIn(txn);
      v = (await repayment.getView(txn))!;
      expect(v.progress(clock.now()).cumulativeCents, 1);
      await repayment.checkIn(txn);
      v = (await repayment.getView(txn))!;
      expect(v.status, 'done');
      expect(v.usedCount, 3);
    });

    test('by_uses N=0 / by_time M=0 拒绝', () async {
      final txn = await ledger.createTransaction(kind: 'expense', amountCents: 100, occurredAt: clock.now());
      expect(() => repayment.create(transactionId: txn, mode: 'by_uses', expectedUses: 0, startDate: '2026-12-01'), throwsArgumentError);
      expect(() => repayment.create(transactionId: txn, mode: 'by_time', expectedMonths: 0, startDate: '2026-12-01'), throwsArgumentError);
    });

    test('by_time 按日历月推进并封顶', () async {
      final txn = await ledger.createTransaction(kind: 'expense', amountCents: 1200, occurredAt: clock.now());
      await repayment.create(transactionId: txn, mode: 'by_time', expectedMonths: 12, startDate: '2026-06-01');
      final v = (await repayment.getView(txn))!;
      final p = v.progress(clock.now());
      expect(p.completedUnits, 6);
      expect(p.cumulativeCents, 600);
      expect(p.remainingCents, 600);
      final future = v.progress(DateTime(2028, 1, 1));
      expect(future.completedUnits, 12);
      expect(future.cumulativeCents, 1200);
    });

    test('用户改回本金额重算进度与状态（RFC-007）', () async {
      final txn = await ledger.createTransaction(kind: 'expense', amountCents: 10000, occurredAt: clock.now());
      await repayment.create(transactionId: txn, mode: 'by_uses', expectedUses: 10, startDate: '2026-12-01');
      for (var i = 0; i < 5; i++) {
        await repayment.checkIn(txn);
      }
      var v = (await repayment.getView(txn))!;
      expect(v.progress(clock.now()).cumulativeCents, 5000);

      await repayment.updateAmount(txn, 20000);
      v = (await repayment.getView(txn))!;
      expect(v.amountCents, 20000);
      expect(v.progress(clock.now()).cumulativeCents, 10000);
      expect(v.status, 'active');

      for (var i = 0; i < 5; i++) {
        await repayment.checkIn(txn);
      }
      v = (await repayment.getView(txn))!;
      expect(v.status, 'done');
      // 改大金额后仍保持 done
      await repayment.updateAmount(txn, 40000);
      v = (await repayment.getView(txn))!;
      expect(v.status, 'done');
      expect(v.progress(clock.now()).cumulativeCents, 40000);
    });

    test('取消回本后不可打卡，进度冻结', () async {
      final txn = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now());
      await repayment.create(transactionId: txn, mode: 'by_uses', expectedUses: 5, startDate: '2026-12-01');
      await repayment.checkIn(txn);
      await repayment.cancel(txn);
      final v = (await repayment.getView(txn))!;
      expect(v.status, 'cancelled');
      expect(() => repayment.checkIn(txn), throwsStateError);
    });

    test('回本项必须关联 expense', () async {
      final inc = await ledger.createTransaction(kind: 'income', amountCents: 100, occurredAt: clock.now());
      expect(() => repayment.create(transactionId: inc, mode: 'by_uses', expectedUses: 2, startDate: '2026-12-01'), throwsStateError);
    });
  });

  group('CreditRepository', () {
    test('占位账单：金额 NULL、短月 clamp、到期日', () async {
      final card = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 31);
      final bill = await credit.ensureBillForMonth(card, '2027-02');
      expect(bill, isNotNull);
      expect(bill!.statementAmountCents, isNull);
      expect(bill.minPaymentCents, isNull);
      expect(bill.status, 'pending');
      expect(bill.dueDate, '2027-02-28');
      // 重复调用不覆盖已有账单
      final again = await credit.ensureBillForMonth(card, '2027-02');
      expect(again!.id, bill.id);
    });

    test('应还额 NULL 时不误置 paid；填金额后正确置 paid', () async {
      final card = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
      final bill = (await credit.ensureBillForMonth(card, '2026-12'))!;
      final txn = await credit.payBill(billId: bill.id, amountCents: 10000, occurredAt: clock.now());
      var b = (await credit.getBill(bill.id))!;
      expect(await credit.paidTotal(bill.id), 10000);
      expect(b.status, 'partial'); // 应还额 NULL → 跳过 paid 判定
      expect(b.repaymentTxnId, txn);

      final txnRow = await (db.select(db.transactions)..where((t) => t.id.equals(txn))).getSingle();
      expect(txnRow.kind, 'transfer');
      expect(txnRow.subtype, 'credit_card_repayment');
      expect(txnRow.creditCardBillId, bill.id);
      // 还款不计收支
      final s = await ledger.summaryForMonth('2026-12');
      expect(s.expenseCents, 0);
      expect(s.incomeCents, 0);
      expect(await ledger.creditCardRepaymentTotal('2026-12'), 10000);

      await credit.updateBill(id: bill.id, amountCents: 20000);
      b = (await credit.getBill(bill.id))!;
      expect(b.status, 'partial');
      await credit.payBill(billId: bill.id, amountCents: 10000, occurredAt: clock.now());
      b = (await credit.getBill(bill.id))!;
      expect(b.status, 'paid');
      expect(await credit.paidTotal(bill.id), 20000);
    });

    test('应还额/最低还款拒 0 与负数', () async {
      final card = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
      final bill = (await credit.ensureBillForMonth(card, '2026-12'))!;
      expect(() => credit.updateBill(id: bill.id, amountCents: 0), throwsArgumentError);
      expect(() => credit.updateBill(id: bill.id, amountCents: -5), throwsArgumentError);
      expect(() => credit.updateBill(id: bill.id, minPaymentCents: 0), throwsArgumentError);
      expect(() => credit.createManualBill(cardId: card, month: '2026-11', dueDate: '2026-11-25', amountCents: 0), throwsArgumentError);
    });

    test('改到期日重置 remind_sent_at', () async {
      final card = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
      final bill = (await credit.ensureBillForMonth(card, '2026-12'))!;
      await (db.update(db.creditCardBills)..where((b) => b.id.equals(bill.id)))
          .write(CreditCardBillsCompanion(remindSentAt: Value(123456)));
      await credit.updateBill(id: bill.id, dueDate: '2026-12-28');
      final b = (await credit.getBill(bill.id))!;
      expect(b.remindSentAt, isNull);
      expect(b.dueDate, '2026-12-28');
    });

    test('逾期检查：due_date < 今天且 pending/partial → overdue', () async {
      final card = await credit.createCard(bankName: '招商银行', billingDay: 1, dueDay: 1);
      final bill = (await credit.ensureBillForMonth(card, '2026-11'))!;
      expect(bill.dueDate, '2026-11-01');
      await credit.checkOverdue();
      final b = (await credit.getBill(bill.id))!;
      expect(b.status, 'overdue');
    });

    test('卡片只存后四位；不存完整卡号', () async {
      final card = await credit.createCard(bankName: '招商银行', nickname: '招行', last4: '3821', billingDay: 5, dueDay: 25);
      final c = (await credit.getCard(card))!;
      expect(c.last4, '3821');
      expect(c.bankName, '招商银行');
    });
  });

  group('Todo / Journal', () {
    test('待办：改 due_at 重置 reminded=NULL；改标题不动 reminded', () async {
      final id = await todo.create(title: '交水电费', dueAt: DateTime(2026, 12, 20, 9));
      await (db.update(db.todos)..where((t) => t.id.equals(id))).write(const TodosCompanion(reminded: Value(999)));
      await todo.update(id: id, title: '交电费');
      var row = await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle();
      expect(row.reminded, 999);
      await todo.update(id: id, dueAt: DateTime(2026, 12, 21, 9));
      row = await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle();
      expect(row.reminded, isNull);
    });

    test('待办：标题为空拒绝；归档=软删可恢复', () async {
      expect(() => todo.create(title: '  '), throwsArgumentError);
      final id = await todo.create(title: '整理房间');
      await todo.archive(id);
      expect((await todo.watchAll().first).where((t) => t.id == id), isEmpty);
      expect((await todo.watchDeleted().first).where((t) => t.id == id), hasLength(1));
      await todo.restore(id);
      expect((await todo.watchAll().first).where((t) => t.id == id), hasLength(1));
    });

    test('日记一天一篇：同日期覆盖不新建；软删后复活清墓碑', () async {
      final id1 = await journal.saveForDate(date: '2026-12-18', content: '第一版');
      final id2 = await journal.saveForDate(date: '2026-12-18', content: '第二版');
      expect(id2, id1);
      final rows = await db.select(db.journals).get();
      expect(rows, hasLength(1));
      expect(rows.first.content, '第二版');

      await journal.softDelete(id1);
      expect(await journal.getByDate('2026-12-18'), isNull);
      final id3 = await journal.saveForDate(date: '2026-12-18', content: '复活版');
      expect(id3, id1);
      final after = await db.select(db.journals).get();
      expect(after, hasLength(1));
      expect(after.first.deletedAt, isNull);
      expect(after.first.content, '复活版');
    });
  });
}
