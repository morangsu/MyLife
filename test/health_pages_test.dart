import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/health/presentation/health_home_page.dart';
import 'package:my_life/features/health/domain/health_models.dart';

void main() {
  testWidgets('健康概览：显示今日摄入/运动/快捷入口与近 7 天汇总', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final s = AppServices(db: db, clock: clock);
    await tester.runAsync(() async {
      await s.health.saveTargets(const HealthTargets(weightKg: 65, targetKcal: 1800, targetProteinG: 90));
      await s.health.createDietLog(localDate: '2026-12-19', mealType: 'lunch', foodName: '米饭（熟）', amountGrams: 150, kcal: 174, proteinG: 3.9, carbsG: 38.9, fatG: 0.5);
      await s.health.createExerciseLog(localDate: '2026-12-19', activityName: '跑步', durationMin: 30, met: 8, caloriesBurned: 260);
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const HealthHomePage(),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('今日摄入'), findsOneWidget);
    expect(find.text('174'), findsOneWidget);
    expect(find.textContaining('今日运动 30 分钟'), findsOneWidget);
    expect(find.text('记录饮食'), findsOneWidget);
    expect(find.text('记录运动'), findsOneWidget);
    expect(find.text('近 7 天'), findsOneWidget);
    expect(find.textContaining('仅供参考'), findsWidgets);
    await tester.runAsync(() async => s.dispose());
  });
}