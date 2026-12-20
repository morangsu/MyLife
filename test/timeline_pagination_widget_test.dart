import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/timeline/presentation/timeline_page.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 120)));
  await tester.pump();
  await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 120)));
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  testWidgets('时间轴：首屏只显示最近窗口，点击「加载更早记录」后出现旧记录', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final s = AppServices(db: db, clock: clock);
    await tester.runAsync(() async {
      await s.ledger.createTransaction(kind: 'expense', amountCents: 1200, occurredAt: DateTime(2026, 12, 19, 8), note: '今天午饭');
      await s.ledger.createTransaction(kind: 'expense', amountCents: 4500, occurredAt: DateTime(2026, 10, 1, 8), note: '旧账单');
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const TimelinePage(),
      ),
    ));
    await _settle(tester);
    expect(find.text('今天午饭'), findsOneWidget);
    expect(find.text('旧账单'), findsNothing);
    expect(find.text('加载更早记录'), findsOneWidget);
    await tester.tap(find.text('加载更早记录'));
    await _settle(tester);
    expect(find.text('旧账单'), findsOneWidget);
    expect(find.text('加载更早记录'), findsNothing);
    await tester.runAsync(() async => s.dispose());
  });
}