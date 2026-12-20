import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/journal/presentation/journal_edit_page.dart';

void main() {
  test('JournalRepository 草稿：保存/读取/覆盖/清除；空内容清除', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 9));
    final s = AppServices(db: db, clock: clock);
    expect(await s.journal.getDraft('2026-12-18'), isNull);
    await s.journal.saveDraft('2026-12-18', content: '草稿一', tags: const ['日常']);
    var d = await s.journal.getDraft('2026-12-18');
    expect(d?.content, '草稿一');
    expect(d?.tags, ['日常']);
    await s.journal.saveDraft('2026-12-18', content: '草稿二', tags: const []);
    d = await s.journal.getDraft('2026-12-18');
    expect(d?.content, '草稿二');
    expect(d?.tags, isEmpty);
    await s.journal.saveDraft('2026-12-18', content: '   ', tags: const []);
    expect(await s.journal.getDraft('2026-12-18'), isNull);
    await s.journal.saveDraft('2026-12-18', content: 'x');
    await s.journal.clearDraft('2026-12-18');
    expect(await s.journal.getDraft('2026-12-18'), isNull);
    await db.close();
  });

  Future<GoRouter> buildRouter(AppServices s) async {
    return GoRouter(initialLocation: '/', routes: [
      GoRoute(path: '/', builder: (c, st) => const JournalEditPage(date: '2026-12-18')),
      GoRoute(path: '/journal', builder: (c, st) => const Scaffold(body: Text('日记列表占位'))),
    ]);
  }

  testWidgets('编辑页：输入防抖自动保存草稿；再次进入恢复草稿', (tester) async {
    final db = AppDatabase.memory();
    final s = AppServices(db: db, clock: FakeClock(DateTime(2026, 12, 18, 9)));
    final router = await buildRouter(s);
    await tester.pumpWidget(AppScope(services: s, child: MaterialApp.router(theme: buildPaperTheme(c: paperLight, brightness: Brightness.light), routerConfig: router)));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '今天写了点东西');
    await tester.pump(const Duration(milliseconds: 900));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    final draft = await tester.runAsync(() => s.journal.getDraft('2026-12-18'));
    expect(draft?.content, '今天写了点东西');
    expect(find.textContaining('草稿自动保存'), findsOneWidget);
    router.go('/journal');
    await tester.pumpAndSettle();
    router.go('/');
    await tester.pumpAndSettle();
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('今天写了点东西'), findsOneWidget);
    expect(find.textContaining('已恢复上次未保存的草稿'), findsWidgets);
    await tester.runAsync(() async => s.dispose());
  });

  testWidgets('编辑页：返回时提示未保存改动；放弃改动清除草稿并离开', (tester) async {
    final db = AppDatabase.memory();
    final s = AppServices(db: db, clock: FakeClock(DateTime(2026, 12, 18, 9)));
    final router = await buildRouter(s);
    await tester.pumpWidget(AppScope(services: s, child: MaterialApp.router(theme: buildPaperTheme(c: paperLight, brightness: Brightness.light), routerConfig: router)));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '未保存的一句话');
    await tester.pump(const Duration(milliseconds: 900));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('有未保存的改动'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('未保存的一句话'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃改动'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('日记列表占位'), findsOneWidget);
    final draft = await tester.runAsync(() => s.journal.getDraft('2026-12-18'));
    expect(draft, isNull);
    await tester.runAsync(() async => s.dispose());
  });

  testWidgets('编辑页：保存后草稿清除且日记落库', (tester) async {
    final db = AppDatabase.memory();
    final s = AppServices(db: db, clock: FakeClock(DateTime(2026, 12, 18, 9)));
    final router = await buildRouter(s);
    await tester.pumpWidget(AppScope(services: s, child: MaterialApp.router(theme: buildPaperTheme(c: paperLight, brightness: Brightness.light), routerConfig: router)));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '正式保存的内容');
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -700), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -700), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    final j = await tester.runAsync(() => s.journal.getByDate('2026-12-18'));
    final d = await tester.runAsync(() => s.journal.getDraft('2026-12-18'));
    expect(j?.content, '正式保存的内容');
    expect(d, isNull);
    expect(find.text('日记列表占位'), findsOneWidget);
    await tester.runAsync(() async => s.dispose());
  });
}
