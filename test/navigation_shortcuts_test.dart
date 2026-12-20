import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/app/router.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/money/money.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/insurance/data/insurance_repository.dart';
import 'package:my_life/features/ledger/presentation/ledger_page.dart';

Future<void> settleAsync(WidgetTester tester, {int ms = 350}) async {
  await tester.pump();
  await tester.runAsync(() async => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> useTallView(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

AppServices testServices(AppDatabase db, FakeClock clock) => AppServices(
  db: db,
  clock: clock,
  aiStore: MemoryKeyValueStore(),
  syncStore: MemoryKeyValueStore(),
);

void main() {
  testWidgets('底部导航：时间轴居中且为默认页；记账/记一笔页就近管理或新建支出', (tester) async {
    await useTallView(tester);
    final db = AppDatabase.memory();
    final s = testServices(db, FakeClock(DateTime(2026, 12, 18, 9)));
    final router = buildRouter();
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp.router(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        routerConfig: router,
      ),
    ));
    await settleAsync(tester, ms: 300);
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    final labels = nav.destinations.cast<NavigationDestination>().map((d) => d.label).toList();
    expect(labels, ['记账', '回本', '时间轴', '待办', '日记']);
    expect(nav.selectedIndex, 2);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/timeline');
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('记账')));
    await settleAsync(tester);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/ledger');
    // 统计卡内的小项：预算 / 订阅 / 保险；快捷胶囊只保留工具入口
    for (final label in ['预算', '订阅', '保险', '分类', '信用卡', '发票']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.byTooltip('上个月'), findsOneWidget);
    expect(find.byTooltip('下个月'), findsOneWidget);
    // 点击统计卡「订阅」直达订阅列表
    final subTile = find.ancestor(of: find.text('订阅'), matching: find.byType(InkWell)).last;
    await tester.ensureVisible(subTile);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(subTile);
    await settleAsync(tester, ms: 450);
    expect(find.text('还没有订阅'), findsOneWidget);
    router.pop();
    await settleAsync(tester, ms: 250);
    await tester.tap(find.byTooltip('记一笔'));
    await settleAsync(tester, ms: 400);
    expect(find.text('其他支出新建'), findsOneWidget);
    for (final label in ['拍照记账', 'AI 记账', '订阅', '保险']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    final hasNewCat = find.text('新建分类').evaluate().isNotEmpty;
    expect(find.text(hasNewCat ? '新建分类' : '管理 / 新建分类'), findsOneWidget);
    final catLabel = hasNewCat ? '新建分类' : '管理 / 新建分类';
    await tester.ensureVisible(find.text(catLabel));
    await tester.pump(const Duration(milliseconds: 200));
    final catBtn = find.ancestor(of: find.text(catLabel), matching: find.byType(TextButton)).last;
    await tester.tap(catBtn);
    await settleAsync(tester, ms: 400);
    expect(find.text('分类管理'), findsWidgets);
    await tester.runAsync(() async => s.dispose());
  });

  testWidgets('记账统计卡：月份切换内嵌、预算/订阅/保险金额与点击月份刷新', (tester) async {
    await useTallView(tester);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 9));
    final s = testServices(db, clock);
    await s.ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 100000);
    await s.ledger.createTransaction(kind: 'expense', amountCents: 2500, occurredAt: clock.now(), note: '午饭');
    await s.subscriptions.create(amountCents: 4300, billingCycle: 'monthly', nextBillingAt: DateTime(2026, 12, 25), note: '视频会员');
    await InsuranceRepository(db: db, clock: clock, ledger: s.ledger).create(amountCents: 12000, insurer: '平安', occurredAt: DateTime(2026, 12, 10));
    final router = GoRouter(initialLocation: '/ledger', routes: [
      GoRoute(path: '/ledger', builder: (c, st) => const LedgerPage()),
    ]);
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp.router(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        routerConfig: router,
      ),
    ));
    await settleAsync(tester, ms: 450);
    await tester.pump(const Duration(milliseconds: 200));
    String money(int cents) => Money.cents(cents).format(symbol: true, thousands: true);
    expect(find.text('2026年12月'), findsOneWidget);
    expect(find.text(money(100000)), findsOneWidget); // 预算金额
    expect(find.text('已用 ${money(18800)}'), findsOneWidget); // 25 + 43 + 120
    expect(find.text('${money(4300)}/月'), findsOneWidget); // 订阅月均
    expect(find.text('1 个活跃'), findsOneWidget);
    expect(find.text(money(12000)), findsOneWidget); // 本月保险
    expect(find.text('本月 1 笔'), findsOneWidget);
    // 月份切换位于统计卡内：切到 11 月后预算未设、保险无记录
    await tester.tap(find.byTooltip('上个月'));
    await settleAsync(tester, ms: 400);
    expect(find.text('2026年11月'), findsOneWidget);
    expect(find.text('未设预算'), findsOneWidget);
    expect(find.text('本月 0 笔'), findsOneWidget);
    await tester.runAsync(() async => s.dispose());
  });
}
