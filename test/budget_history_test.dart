import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late LedgerRepository ledger;
  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    ledger = LedgerRepository(db, clock, TagService(db));
  });
  tearDown(() async => db.close());

  test('budgetHistory：近 4 个月总预算/分类合计/支出/接近与超支计数', () async {
    final catA = await ledger.addCategory('餐饮');
    final catB = await ledger.addCategory('交通');
    // 2026-10：总预算 10000，支出 3000（正常）
    await ledger.upsertBudget(month: '2026-10', categoryId: 0, limitCents: 10000);
    await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: DateTime(2026, 10, 5, 12));
    // 2026-11：总预算 10000 + 分类 A 5000 / B 1000；A 4500（接近）、B 1500（超支）、总支出 6000（正常）
    await ledger.upsertBudget(month: '2026-11', categoryId: 0, limitCents: 10000);
    await ledger.upsertBudget(month: '2026-11', categoryId: catA, limitCents: 5000);
    await ledger.upsertBudget(month: '2026-11', categoryId: catB, limitCents: 1000);
    await ledger.createTransaction(kind: 'expense', amountCents: 4500, categoryId: catA, occurredAt: DateTime(2026, 11, 10, 12));
    await ledger.createTransaction(kind: 'expense', amountCents: 1500, categoryId: catB, occurredAt: DateTime(2026, 11, 11, 12));
    // 2026-12：总预算 5000，支出 6000（超支）
    await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 5000);
    await ledger.createTransaction(kind: 'expense', amountCents: 6000, occurredAt: DateTime(2026, 12, 3, 12));
    final history = await ledger.budgetHistory('2026-12', months: 4);
    expect(history.map((p) => p.month).toList(), ['2026-09', '2026-10', '2026-11', '2026-12']);
    final sep = history[0];
    expect(sep.totalBudgetCents, isNull);
    expect(sep.categoryBudgetTotalCents, 0);
    expect(sep.spentCents, 0);
    final oct = history[1];
    expect(oct.totalBudgetCents, 10000);
    expect(oct.categoryBudgetTotalCents, 0);
    expect(oct.spentCents, 3000);
    expect(oct.nearCount, 0);
    expect(oct.overCount, 0);
    final nov = history[2];
    expect(nov.totalBudgetCents, 10000);
    expect(nov.categoryBudgetTotalCents, 6000);
    expect(nov.spentCents, 6000);
    expect(nov.nearCount, 1);
    expect(nov.overCount, 1);
    final dec = history[3];
    expect(dec.totalBudgetCents, 5000);
    expect(dec.spentCents, 6000);
    expect(dec.nearCount, 0);
    expect(dec.overCount, 1);
  });

  test('预算提醒：接近/超支各一次并通过 onBudgetAlerts 回调通知', () async {
    final events = <BudgetAlertEvent>[];
    ledger.onBudgetAlerts = events.addAll;
    await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 10000);
    await ledger.createTransaction(kind: 'expense', amountCents: 8000, occurredAt: DateTime(2026, 12, 5, 12));
    await Future<void>.delayed(Duration.zero);
    expect(events.map((e) => e.kind).toList(), ['near']);
    await ledger.createTransaction(kind: 'expense', amountCents: 2500, occurredAt: DateTime(2026, 12, 6, 12));
    await Future<void>.delayed(Duration.zero);
    expect(events.map((e) => e.kind).toList(), ['near', 'over']);
    await ledger.createTransaction(kind: 'expense', amountCents: 100, occurredAt: DateTime(2026, 12, 7, 12));
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(2));
    expect(events.first.categoryId, 0);
    expect(events.last.spentCents, 10500);
    expect(await ledger.checkBudgetAlerts('2026-12'), isEmpty);
  });
}
