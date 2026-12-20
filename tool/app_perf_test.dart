import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/timeline/presentation/timeline_page.dart';

/// 真机/模拟器性能基线（需要设备，不属于默认 flutter test）：
///   flutter drive --driver=tool/integration_test_driver.dart \
///     --target=tool/app_perf_test.dart --profile -d `<device>`
/// 结果报告写入 build/integration_response_data.json（FrameTiming 摘要 + timeline）。
/// 说明：不启动真实 AppServices bootstrap/真实数据库，避免影响设备上的正式数据。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('时间轴首屏与滚动帧耗时基线（内存库 2400 条）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final s = AppServices(db: db, clock: clock);
    await tester.runAsync(() async {
      await db.batch((b) {
        for (var i = 0; i < 2400; i++) {
          final day = DateTime(2026, 8, 22 + (i % 120));
          final ms = day.millisecondsSinceEpoch;
          b.insert(db.transactions, TransactionsCompanion.insert(
            kind: i % 8 == 0 ? 'income' : 'expense',
            amountCents: 100 + i,
            note: Value('perf note $i'),
            tagsJson: Value(i % 4 == 0 ? '["日常"]' : '["其他"]'),
            occurredAt: ms,
            localDate: localDate(day),
            createdAt: ms,
            updatedAt: ms,
          ));
        }
      });
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const TimelinePage(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ListView), findsWidgets);
    await binding.watchPerformance(() async {
      final list = find.byType(ListView).first;
      for (var i = 0; i < 8; i++) {
        await tester.drag(list, const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 16));
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }, reportKey: 'timeline_scroll');
    await tester.runAsync(() async => s.dispose());
  });
}