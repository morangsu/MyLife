import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/timeline/presentation/timeline_page.dart';

void main() {
  testWidgets('时间轴：新增流水后 notifyChanged 触发刷新', (tester) async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final s = AppServices(db: db, clock: clock);
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(
        theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
        home: const TimelinePage(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('今天还没有记录'), findsOneWidget);

    await tester.runAsync(() async {
      await s.ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
    });
    s.notifyChanged();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('今天还没有记录'), findsNothing);
    expect(find.textContaining('-30.00'), findsOneWidget);
    await tester.runAsync(() async => s.dispose());
  });
}
