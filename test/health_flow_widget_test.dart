import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/health/presentation/diet_edit_page.dart';
import 'package:my_life/features/health/presentation/diet_list_page.dart';
import 'package:my_life/features/health/presentation/food_library_page.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 120)));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 120)));
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('饮食记录流程：空态 → 新建 → 选择内置食物自动估算 → 保存后列表显示', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final s = AppServices(db: db, clock: clock);
    final router = GoRouter(initialLocation: '/health/diet', routes: [
      GoRoute(path: '/health/diet', builder: (c, st) => const DietListPage()),
      GoRoute(path: '/health/diet/new', builder: (c, st) => DietEditPage(initialDate: st.uri.queryParameters['date'])),
      GoRoute(path: '/health/diet/edit/:id', builder: (c, st) => DietEditPage(id: int.parse(st.pathParameters['id']!))),
      GoRoute(path: '/health/foods', builder: (c, st) => const FoodLibraryPage()),
    ]);
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp.router(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        routerConfig: router,
      ),
    ));
    await _settle(tester);
    expect(find.textContaining('还没有饮食记录'), findsOneWidget);
    await tester.tap(find.text('记录饮食'));
    await _settle(tester);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('搜索并选择食物'), findsOneWidget);
    await tester.tap(find.text('搜索并选择食物'));
    await _settle(tester);
    expect(find.text('选择食物'), findsOneWidget);
    await tester.tap(find.text('米饭（熟）').last);
    await _settle(tester);
    expect(find.text('搜索并选择食物'), findsNothing);
    expect(find.text('米饭（熟）'), findsWidgets);
    // 选定后份量默认 150g，热量 116 × 1.5 = 174 自动填入
    expect(find.text('174'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await _settle(tester);
    await _settle(tester);
    expect(find.text('米饭（熟）'), findsOneWidget);
    expect(find.textContaining('约 174 千卡'), findsOneWidget);
    expect(find.textContaining('150g'), findsOneWidget);
    await tester.runAsync(() async => s.dispose());
    router.dispose();
  });
}