import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/settings/data/db_encryption_service.dart';
import 'package:my_life/features/settings/presentation/settings_page.dart';

void main() {
  testWidgets('S-01 设置页：AI 关闭时 AI 助手/审计日志置灰并提示，AI 设置仍可进入；开启后恢复', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final aiStore = MemoryKeyValueStore();
    final s = AppServices(db: db, clock: clock, keyStore: MemoryEncryptionKeyStore(), aiStore: aiStore);
    await tester.runAsync(() async {
      await s.aiConfigStore.saveConfig(const AiConfig(enabled: false));
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const SettingsPage(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('AI 未启用（到 AI 设置开启）'), findsOneWidget);
    expect(find.text('AI 未启用 · 在此开启'), findsOneWidget);

    await tester.tap(find.text('AI 助手'));
    await tester.pump();
    expect(find.text('AI 未启用，可到「AI 设置」开启'), findsOneWidget);

    await tester.runAsync(() async {
      await s.aiConfigStore.saveConfig(const AiConfig(enabled: true));
    });
    s.notifyChanged();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('对话记账 / 整理 / 写日记 / 检索 · 可撤销'), findsOneWidget);
    expect(find.text('AI 未启用（到 AI 设置开启）'), findsNothing);
    expect(find.text('AI 未启用 · 在此开启'), findsNothing);

    await tester.runAsync(() async => s.dispose());
  });
}
