import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/notifications/domain/catch_up_service.dart';
import 'package:my_life/features/subscription/data/subscription_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late SubscriptionRepository subs;
  late CatchUpService catchUp;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    subs = SubscriptionRepository(db: db, clock: clock, ledger: ledger);
    catchUp = CatchUpService(db: db, clock: clock, ledger: ledger);
  });

  tearDown(() async => db.close());

  test('新建订阅：写入 expense/subtype=subscription 流水 + subscriptions 附属行', () async {
    final catId = await ledger.addCategory('娱乐');
    final id = await subs.create(
      amountCents: 1500,
      billingCycle: 'monthly',
      nextBillingAt: DateTime(2027, 1, 10, 9),
      note: '音乐订阅',
      categoryId: catId,
      tags: ['娱乐'],
    );
    final txn = (await ledger.getById(id))!;
    expect(txn.kind, 'expense');
    expect(txn.subtype, 'subscription');
    expect(txn.amountCents, 1500);
    expect(txn.note, '音乐订阅');
    expect(txn.categoryId, catId);
    expect(tagServiceDecode(txn.tagsJson), ['娱乐']);

    final views = await subs.watchAll().first;
    expect(views, hasLength(1));
    final v = views.first;
    expect(v.transactionId, id);
    expect(v.billingCycle, 'monthly');
    expect(v.nextBillingAt, DateTime(2027, 1, 10, 9).millisecondsSinceEpoch);
    expect(v.autoRenew, isTrue);
    expect(v.status, 'active');
    expect(v.remindSentAt, isNull);
    expect(v.name, '音乐订阅');
  });

  test('非法周期与金额 0 拒绝', () async {
    expect(
      () => subs.create(amountCents: 100, billingCycle: 'daily', nextBillingAt: clock.now()),
      throwsArgumentError,
    );
    expect(
      () => subs.create(amountCents: 0, billingCycle: 'monthly', nextBillingAt: clock.now()),
      throwsArgumentError,
    );
  });

  test('确认续费：生成新支出流水并推进下次扣费日（跨月 clamp 到月末），重置提醒标记', () async {
    final id = await subs.create(
      amountCents: 1500,
      billingCycle: 'monthly',
      nextBillingAt: DateTime(2027, 1, 31, 9),
      note: '音乐订阅',
      tags: ['娱乐'],
    );
    await (db.update(db.subscriptions)..where((s) => s.transactionId.equals(id)))
        .write(const SubscriptionsCompanion(remindSentAt: Value(12345)));
    clock.set(DateTime(2027, 2, 1, 10));

    final newId = await subs.renew(id);
    expect(newId, isNot(id));
    final newTxn = (await ledger.getById(newId))!;
    expect(newTxn.kind, 'expense');
    expect(newTxn.subtype, 'subscription');
    expect(newTxn.amountCents, 1500);
    expect(newTxn.note, '音乐订阅');
    expect(tagServiceDecode(newTxn.tagsJson), ['娱乐']);

    final v = (await subs.getView(id))!;
    expect(v.nextBillingAt, DateTime(2027, 2, 28, 9).millisecondsSinceEpoch);
    expect(v.remindSentAt, isNull);
    expect(await db.select(db.transactions).get(), hasLength(2));
  });

  test('周/季/年周期推进', () async {
    final weekly = await subs.create(amountCents: 100, billingCycle: 'weekly', nextBillingAt: DateTime(2027, 1, 31, 9));
    await subs.renew(weekly);
    expect((await subs.getView(weekly))!.nextBillingAt, DateTime(2027, 2, 7, 9).millisecondsSinceEpoch);

    final quarterly = await subs.create(amountCents: 100, billingCycle: 'quarterly', nextBillingAt: DateTime(2027, 1, 31, 9));
    await subs.renew(quarterly);
    expect((await subs.getView(quarterly))!.nextBillingAt, DateTime(2027, 4, 30, 9).millisecondsSinceEpoch);

    final yearly = await subs.create(amountCents: 100, billingCycle: 'yearly', nextBillingAt: DateTime(2027, 2, 28, 9));
    await subs.renew(yearly);
    expect((await subs.getView(yearly))!.nextBillingAt, DateTime(2028, 2, 28, 9).millisecondsSinceEpoch);
  });

  test('取消订阅后不可续费；取消不删除历史流水', () async {
    final id = await subs.create(amountCents: 800, billingCycle: 'monthly', nextBillingAt: DateTime(2027, 1, 1, 9));
    await subs.cancel(id);
    expect((await subs.getView(id))!.status, 'cancelled');
    await expectLater(subs.renew(id), throwsStateError);
    expect(await db.select(db.transactions).get(), hasLength(1));
  });

  test('流水软删除后订阅不再出现在列表，续费被拒', () async {
    final id = await subs.create(amountCents: 800, billingCycle: 'monthly', nextBillingAt: DateTime(2027, 1, 1, 9));
    await ledger.softDeleteTransaction(id);
    expect(await subs.watchAll().first, isEmpty);
    await expectLater(subs.renew(id), throwsStateError);
  });

  test('订阅到期只提醒一次（不自动生成流水）；确认续费并到下一个周期后再次提醒', () async {
    final due = DateTime(2026, 12, 18, 9);
    final id = await subs.create(amountCents: 1500, billingCycle: 'monthly', nextBillingAt: due, note: '音乐订阅');
    // 到期：catchUp 仅发提醒事件、写 remind_sent_at，不生成新流水
    var events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'subscription'), hasLength(1));
    expect(events.first.body, contains('音乐订阅'));
    expect(events.first.body, contains('不会自动记账'));
    expect(await db.select(db.transactions).get(), hasLength(1));
    expect((await subs.getView(id))!.remindSentAt, isNotNull);

    // 再次 catchUp 不重复提醒
    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'subscription'), isEmpty);
    expect(await db.select(db.transactions).get(), hasLength(1));

    // 用户确认续费 → 新流水 + 推进到 2027-01-18 09:00，并重置提醒
    final newId = await subs.renew(id);
    expect(await ledger.getById(newId), isNotNull);
    final v = (await subs.getView(id))!;
    expect(v.nextBillingAt, DateTime(2027, 1, 18, 9).millisecondsSinceEpoch);
    expect(v.remindSentAt, isNull);

    // 下一个周期到期时再次提醒
    clock.set(DateTime(2027, 1, 18, 9, 30));
    events = await catchUp.catchUp();
    expect(events.where((e) => e.type == 'subscription'), hasLength(1));
  });
}

List<String> tagServiceDecode(String json) => TagService.decode(json);
