import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/app/router.dart';
import 'package:my_life/core/app_strings.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/settings/presentation/settings_page.dart';

AppServices _services(AppDatabase db, FakeClock clock) => AppServices(
  db: db,
  clock: clock,
  aiStore: MemoryKeyValueStore(),
  syncStore: MemoryKeyValueStore(),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 350)));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('语言偏好默认 system，可持久化 zh/en，非法值降级', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 20, 9));
    final settings = AppSettingsService(db, clock);
    expect(await settings.language(), 'system');
    await settings.setLanguage('en');
    expect(await settings.language(), 'en');
    await settings.setLanguage('fr');
    expect(await settings.language(), 'system');
    await settings.setLanguage('zh');
    expect(await settings.language(), 'zh');
    expect(AppStrings.en.t('settings.title'), 'Settings');
    expect(AppStrings.zh.t('settings.title'), '设置');
    expect(AppStrings.en.t('nav.timeline'), 'Timeline');
    expect(AppStrings.en.tr('发卡行'), 'Issuer');
    expect(AppStrings.en.tr('还款历史'), 'Payment history');
    expect(AppStrings.en.tr('饮食记录'), 'Food log');
    await db.close();
  });

  testWidgets('宽屏（>=1200dp）使用 NavigationRail，并支持英文外壳与语义标签', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final s = _services(db, FakeClock(DateTime(2026, 12, 20, 9)));
    final router = buildRouter();
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp.router(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        locale: const Locale('en'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: [AppStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        routerConfig: router,
      ),
    ));
    await _settle(tester);
    final handle = tester.ensureSemantics();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    for (final label in ['Ledger', 'Payback', 'Timeline', 'To-do', 'Journal']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.bySemanticsLabel('Main navigation'), findsOneWidget);
    handle.dispose();
    await tester.runAsync(() async => s.dispose());
  });

  testWidgets('手机宽度保持底部 NavigationBar 与中文导航', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final s = _services(db, FakeClock(DateTime(2026, 12, 20, 9)));
    final router = buildRouter();
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp.router(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: [AppStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        routerConfig: router,
      ),
    ));
    await _settle(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    for (final label in ['记账', '回本', '时间轴', '待办', '日记']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    await tester.runAsync(() async => s.dispose());
  });

  testWidgets('设置页英文文案：显示 Language 并点击 English 持久化', (tester) async {
    final db = AppDatabase.memory();
    final s = _services(db, FakeClock(DateTime(2026, 12, 20, 9)));
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        locale: const Locale('en'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: [AppStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        home: const SettingsPage(),
      ),
    ));
    await _settle(tester);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('English'), findsWidgets);
    await tester.tap(find.text('English').last);
    await tester.pump();
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(s.language.value, 'en');
    expect(await s.appSettings.language(), 'en');
    await tester.runAsync(() async => s.dispose());
  });
}
