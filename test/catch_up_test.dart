import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/credit/data/credit_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/notifications/domain/catch_up_service.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late CreditRepository credit;
  late TodoRepository todo;
  late CatchUpService catchUp;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 9, 30));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    credit = CreditRepository(db, clock);
    todo = TodoRepository(db, clock, tags);
    catchUp = CatchUpService(db: db, clock: clock, ledger: ledger);
  });

  tearDown(() async => db.close());

  test('待办到期补提醒：去抖一次；改截止日重置后可再次提醒', () async {
    final id = await todo.create(title: '交水电费', dueAt: DateTime(2026, 12, 18, 9));
    var events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'todo'), hasLength(1));
    expect(events.first.body, contains('交水电费'));

    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'todo'), isEmpty);

    // 改到未来：reminded 重置为 NULL
    await todo.update(id: id, dueAt: DateTime(2026, 12, 18, 10));
    final row = await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle();
    expect(row.reminded, isNull);
    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'todo'), isEmpty);

    clock.set(DateTime(2026, 12, 18, 10, 5));
    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'todo'), hasLength(1));
  });

  test('账单补建占位：金额 NULL，按当前月生成且不重复', () async {
    await credit.createCard(bankName: '招商银行', nickname: '招行', billingDay: 5, dueDay: 25);
    await catchUp.catchUp();
    var bills = await db.select(db.creditCardBills).get();
    expect(bills, hasLength(1));
    expect(bills.first.statementMonth, '2026-12');
    expect(bills.first.dueDate, '2026-12-25');
    expect(bills.first.statementAmountCents, isNull);
    expect(bills.first.remindSentAt, isNull);
    expect(bills.first.status, 'pending');

    await catchUp.catchUp();
    bills = await db.select(db.creditCardBills).get();
    expect(bills, hasLength(1));
  });

  test('账单提醒：到期前 N 天触发一次；逾期置 overdue 且不重复提醒', () async {
    await credit.createCard(bankName: '招商银行', nickname: '招行', billingDay: 5, dueDay: 25, remindDays: 3);
    await catchUp.catchUp();
    // 12-18 尚未进入提醒窗口（12-22 起）
    expect((await catchUp.catchUp()).where((e) => e.type == 'bill'), isEmpty);

    clock.set(DateTime(2026, 12, 22, 8, 0));
    var events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'bill'), hasLength(1));
    expect(events.first.body, contains('2026-12-25'));
    expect(events.first.body, contains('待填写'));
    var bill = (await db.select(db.creditCardBills).get()).first;
    expect(bill.remindSentAt, isNotNull);

    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'bill'), isEmpty);

    // 逾期：置 overdue；已提醒过不再重发
    clock.set(DateTime(2026, 12, 26, 8, 0));
    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'bill'), isEmpty);
    bill = (await db.select(db.creditCardBills).get()).first;
    expect(bill.status, 'overdue');
    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    expect(txns, isEmpty);
  });

  test('关闭提醒的卡片不触发账单提醒', () async {
    await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25, remindDays: 3, remindEnabled: false);
    clock.set(DateTime(2026, 12, 23, 8, 0));
    final events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'bill'), isEmpty);
  });

  test('多账期补建：从卡片创建月到当月逐月补占位账单（不覆盖手改）', () async {
    clock.set(DateTime(2026, 10, 3, 10));
    final cardId = await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25);
    // 只建 11 月占位并手改到期日
    clock.set(DateTime(2026, 11, 2, 10));
    await catchUp.catchUp();
    final nov = (await db.select(db.creditCardBills).get()).firstWhere((b) => b.statementMonth == '2026-11');
    await credit.updateBill(id: nov.id, dueDate: '2026-11-28');

    clock.set(DateTime(2026, 12, 18, 9));
    await catchUp.catchUp();
    final bills = await db.select(db.creditCardBills).get();
    expect(bills.map((b) => b.statementMonth).toSet(), {'2026-10', '2026-11', '2026-12'});
    expect(bills.where((b) => b.cardId == cardId).length, 3);
    final novAfter = bills.firstWhere((b) => b.statementMonth == '2026-11');
    expect(novAfter.dueDate, '2026-11-28'); // 手改不被覆盖
  });

  test('订阅续费提醒：一次；不自动生成流水', () async {
    final txnId = await ledger.createTransaction(
      kind: 'expense',
      subtype: 'subscription',
      amountCents: 1500,
      occurredAt: clock.now(),
      note: '音乐订阅',
    );
    await db.into(db.subscriptions).insert(SubscriptionsCompanion.insert(
          transactionId: Value(txnId),
          billingCycle: 'monthly',
          nextBillingAt: Value(DateTime(2026, 12, 18, 8).millisecondsSinceEpoch),
        ));
    var events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'subscription'), hasLength(1));
    expect(events.first.body, contains('音乐订阅'));
    expect(events.first.body, contains('不会自动记账'));

    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'subscription'), isEmpty);

    final sub = await db.select(db.subscriptions).getSingle();
    expect(sub.remindSentAt, isNotNull);
    final txns = await db.select(db.transactions).get();
    expect(txns, hasLength(1)); // 仅原始订阅支出，无自动记账
    expect(await ledger.creditCardRepaymentTotal('2026-12'), 0);
  });

  test('预算去抖：catchUp 触发接近提醒一次；写流水触发超支回调', () async {
    final catId = await ledger.addCategory('餐饮');
    await ledger.upsertBudget(month: '2026-12', categoryId: catId, limitCents: 10000);
    final now = clock.now();
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          kind: 'expense',
          amountCents: 8000,
          categoryId: Value(catId),
          occurredAt: now.millisecondsSinceEpoch,
          localDate: localDate(now),
          createdAt: now.millisecondsSinceEpoch,
          updatedAt: now.millisecondsSinceEpoch,
        ));
    var events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'budget'), hasLength(1));
    expect(events.first.title, '预算接近上限');
    expect(events.first.body, contains('餐饮'));

    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'budget'), isEmpty);

    final captured = <BudgetAlertEvent>[];
    ledger.onBudgetAlerts = captured.addAll;
    await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), categoryId: catId);
    await Future<void>.delayed(Duration.zero);
    expect(captured.where((e) => e.kind == 'over'), hasLength(1));

    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'budget'), isEmpty);
  });

  test('upcoming：为未来待办/账单/订阅排定精确提醒，已触发的不再列入', () async {
    await todo.create(title: '明天的事', dueAt: DateTime(2026, 12, 18, 10));
    await todo.create(title: '已到期', dueAt: DateTime(2026, 12, 18, 9));
    await credit.createCard(bankName: '招商银行', billingDay: 5, dueDay: 25, remindDays: 3);
    await catchUp.catchUp();
    // 账单 12 月已补建；此刻 09:30，未来提醒 = 待办 10:00 + 账单 12-22 09:00
    var planned = await catchUp.upcoming();
    expect(planned.where((p) => p.event.type == 'todo'), hasLength(1));
    expect(planned.firstWhere((p) => p.event.type == 'todo').at, DateTime(2026, 12, 18, 10));
    expect(planned.where((p) => p.event.type == 'bill'), hasLength(1));
    expect(planned.firstWhere((p) => p.event.type == 'bill').at, DateTime(2026, 12, 22, 9));

    // 已触发的待办不再出现在 upcoming
    clock.set(DateTime(2026, 12, 18, 9, 40));
    await catchUp.catchUp();
    planned = await catchUp.upcoming();
    expect(planned.where((p) => p.event.type == 'todo' && p.event.body.contains('已到期')), isEmpty);
  });
}
