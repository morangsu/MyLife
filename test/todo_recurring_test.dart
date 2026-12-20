import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TodoRepository todo;
  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    todo = TodoRepository(db, clock, TagService(db));
  });
  tearDown(() async => db.close());

  test('重复规则校验：未知规则拒绝；create/update 可设与清除', () async {
    await expectLater(todo.create(title: 'x', repeatRule: 'hourly'), throwsArgumentError);
    final id = await todo.create(title: '每周复盘', repeatRule: 'weekly');
    expect((await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle()).repeatRule, 'weekly');
    await todo.update(id: id, repeatRule: 'monthly');
    expect((await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle()).repeatRule, 'monthly');
    await todo.update(id: id, clearRepeat: true);
    expect((await (db.select(db.todos)..where((t) => t.id.equals(id))).getSingle()).repeatRule, isNull);
  });

  test('daily：完成生成下一天；重复勾选不重复生成', () async {
    final id = await todo.create(title: '喝水', dueAt: DateTime(2026, 12, 18, 9), tags: const ['生活'], note: '每天一杯', repeatRule: 'daily');
    final nextId = await todo.toggleDone(id, true);
    expect(nextId, isNotNull);
    final rows = await db.select(db.todos).get();
    expect(rows, hasLength(2));
    final old = rows.firstWhere((t) => t.id == id);
    final next = rows.firstWhere((t) => t.id == nextId);
    expect(old.done, isTrue);
    expect(next.done, isFalse);
    expect(next.title, '喝水');
    expect(next.note, '每天一杯');
    expect(next.repeatRule, 'daily');
    expect(next.dueAt, DateTime(2026, 12, 19, 9).millisecondsSinceEpoch);
    expect(next.reminded, isNull);
    expect(TagService.decode(next.tagsJson), ['生活']);
    expect(await todo.toggleDone(id, true), isNull);
    expect(await db.select(db.todos).get(), hasLength(2));
  });

  test('weekly / monthly clamp / yearly clamp 推进日期', () async {
    final w = await todo.create(title: '周会', dueAt: DateTime(2026, 12, 18, 9), repeatRule: 'weekly');
    final wNext = await todo.toggleDone(w, true);
    expect((await (db.select(db.todos)..where((t) => t.id.equals(wNext!))).getSingle()).dueAt, DateTime(2026, 12, 25, 9).millisecondsSinceEpoch);
    final m = await todo.create(title: '月账单', dueAt: DateTime(2026, 1, 31, 9), repeatRule: 'monthly');
    final mNext = await todo.toggleDone(m, true);
    expect((await (db.select(db.todos)..where((t) => t.id.equals(mNext!))).getSingle()).dueAt, DateTime(2026, 2, 28, 9).millisecondsSinceEpoch);
    final y = await todo.create(title: '年检', dueAt: DateTime(2024, 2, 29, 9), repeatRule: 'yearly');
    final yNext = await todo.toggleDone(y, true);
    expect((await (db.select(db.todos)..where((t) => t.id.equals(yNext!))).getSingle()).dueAt, DateTime(2025, 2, 28, 9).millisecondsSinceEpoch);
  });

  test('无重复规则完成不生成；取消完成不生成', () async {
    final plain = await todo.create(title: '一次性');
    expect(await todo.toggleDone(plain, true), isNull);
    expect(await db.select(db.todos).get(), hasLength(1));
    final rep = await todo.create(title: '重复', dueAt: DateTime(2026, 12, 18, 9), repeatRule: 'daily');
    expect(await todo.toggleDone(rep, false), isNull);
    expect(await db.select(db.todos).get(), hasLength(2));
    expect((await (db.select(db.todos)..where((t) => t.id.equals(rep))).getSingle()).done, isFalse);
  });

  test('子任务：添加/排序/完成/改名/软删/异常', () async {
    final id = await todo.create(title: '搬家');
    await expectLater(todo.addSubtask(999, '不存在'), throwsStateError);
    await expectLater(todo.addSubtask(id, '   '), throwsArgumentError);
    final a = await todo.addSubtask(id, '打包书籍');
    final b = await todo.addSubtask(id, '预约搬家公司');
    var subs = await todo.subtasksFor(id);
    expect(subs.map((s) => s.title).toList(), ['打包书籍', '预约搬家公司']);
    expect(subs.map((s) => s.sortOrder).toList(), [0, 1]);
    await todo.toggleSubtask(a, true);
    await todo.updateSubtask(b, title: '预约搬家公司（上午）');
    subs = await todo.subtasksFor(id);
    expect(subs.firstWhere((s) => s.id == a).done, isTrue);
    expect(subs.firstWhere((s) => s.id == b).title, '预约搬家公司（上午）');
    await expectLater(todo.updateSubtask(b, title: ''), throwsArgumentError);
    await todo.deleteSubtask(b);
    subs = await todo.subtasksFor(id);
    expect(subs.map((s) => s.title).toList(), ['打包书籍']);
    expect((await todo.watchAllSubtasks().first).length, 1);
    expect((await todo.watchSubtasks(id).first).single.id, a);
  });
}
