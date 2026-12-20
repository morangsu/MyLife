import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/timeline/data/timeline_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  test('时间轴窗口分页：最近 30 天 + 未来项、边界、标签全量、逐步加载更早且不重不漏', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final todo = TodoRepository(db, clock, tags);
    final journal = JournalRepository(db, clock, tags);
    final repo = TimelineRepository(db, clock);

    final catId = await ledger.addCategory('餐饮');
    final todayId = await ledger.createTransaction(
      kind: 'expense', amountCents: 1200, occurredAt: DateTime(2026, 12, 19, 8),
      note: 'today', categoryId: catId, tags: ['日常'],
    );
    final yesterdayId = await ledger.createTransaction(
      kind: 'expense', amountCents: 2300, occurredAt: DateTime(2026, 12, 18, 9),
      note: 'yesterday', tags: ['日常'],
    );
    // 窗口边界：today-29 天 = 2026-11-20（含）；再早一天在下一窗口
    final edgeInId = await ledger.createTransaction(
      kind: 'expense', amountCents: 3100, occurredAt: DateTime(2026, 11, 20, 10),
      note: 'edge-in', tags: ['边界'],
    );
    final edgeOutId = await ledger.createTransaction(
      kind: 'expense', amountCents: 4100, occurredAt: DateTime(2026, 11, 19, 10),
      note: 'edge-out', tags: ['旧标签'],
    );
    final octId = await ledger.createTransaction(
      kind: 'income', amountCents: 5100, occurredAt: DateTime(2026, 10, 1, 10),
      note: 'oct', tags: ['旧标签'],
    );
    final deletedTxnId = await ledger.createTransaction(
      kind: 'expense', amountCents: 6100, occurredAt: DateTime(2026, 12, 19, 11),
      note: 'deleted', tags: ['已删'],
    );
    await ledger.softDeleteTransaction(deletedTxnId);
    final journalId = await journal.saveForDate(
      date: '2026-12-15', content: '第一行\n第二行', tags: ['日记'],
    );
    final dueTodoId = await todo.create(
      title: 'due todo', dueAt: DateTime(2026, 12, 10, 9), tags: ['待办'],
    );
    final futureTodoId = await todo.create(
      title: 'future todo', dueAt: DateTime(2027, 1, 10, 9), tags: ['未来'],
    );
    // 无 due 的待办按 createdAt 落日期：先拨到 2026-09-01 再创建
    clock.current = DateTime(2026, 9, 1, 9);
    final oldTodoId = await todo.create(title: 'old todo', tags: ['旧标签']);
    // 删除的待办不应出现也不应贡献标签
    final deletedTodoId = await todo.create(title: 'deleted todo', dueAt: DateTime(2026, 12, 19, 9), tags: ['已删']);
    clock.current = DateTime(2026, 12, 19, 12);
    await (db.update(db.todos)..where((t) => t.id.equals(deletedTodoId)))
        .write(TodosCompanion(deletedAt: Value(clock.now().millisecondsSinceEpoch)));

    final page1 = await repo.loadInitial();
    final ids1 = {for (final e in page1.entries) '${e.type}:${e.id}'};
    expect(ids1, containsAll([
      'transaction:$todayId',
      'transaction:$yesterdayId',
      'transaction:$edgeInId',
      'todo:$dueTodoId',
      'todo:$futureTodoId',
      'journal:$journalId',
    ]));
    expect(ids1, isNot(contains('transaction:$edgeOutId')));
    expect(ids1, isNot(contains('transaction:$octId')));
    expect(ids1, isNot(contains('transaction:$deletedTxnId')));
    expect(ids1, isNot(contains('todo:$oldTodoId')));
    expect(ids1, isNot(contains('todo:$deletedTodoId')));
    // 排序：日期倒序（未来待办在最前），同日按 id 倒序
    expect(page1.entries.first.type, 'todo');
    expect(page1.entries.first.id, futureTodoId);
    for (var i = 1; i < page1.entries.length; i++) {
      final a = page1.entries[i - 1];
      final b = page1.entries[i];
      expect(a.date.compareTo(b.date) >= 0, isTrue);
    }
    final todayEntry = page1.entries.firstWhere((e) => e.type == 'transaction' && e.id == todayId);
    expect(todayEntry.title, 'today');
    expect(todayEntry.subtitle, contains('餐饮'));
    expect(todayEntry.subtitle, contains('支出'));
    expect(todayEntry.amountCents, 1200);
    final journalEntry = page1.entries.firstWhere((e) => e.type == 'journal');
    expect(journalEntry.title, '第一行');
    expect(journalEntry.subtitle, '日记');
    expect(page1.hasMore, isTrue);
    expect(page1.nextBeforeDate, '2026-11-20');

    // 标签包含未加载更早窗口里的标签；排除软删记录标签
    final allTags = await repo.loadAllTags();
    expect(allTags, containsAll(['日常', '边界', '旧标签', '日记', '待办', '未来']));
    expect(allTags, isNot(contains('已删')));

    // 第二页：2026-11-19（窗口 [2026-10-21, 2026-11-19]）
    final page2 = await repo.loadOlder(beforeDate: page1.nextBeforeDate!);
    final ids2 = {for (final e in page2.entries) '${e.type}:${e.id}'};
    expect(ids2, {'transaction:$edgeOutId'});
    expect(page2.hasMore, isTrue);
    expect(page2.nextBeforeDate, '2026-10-21');

    // 第三页：2026-10-01（窗口 [2026-09-02, 2026-10-01]）
    final page3 = await repo.loadOlder(beforeDate: page2.nextBeforeDate!);
    final ids3 = {for (final e in page3.entries) '${e.type}:${e.id}'};
    expect(ids3, {'transaction:$octId'});
    expect(page3.hasMore, isTrue);
    expect(page3.nextBeforeDate, '2026-09-02');

    // 第四页：只剩 2026-09-01 无 due 待办，之后无更多
    final page4 = await repo.loadOlder(beforeDate: page3.nextBeforeDate!);
    final ids4 = {for (final e in page4.entries) '${e.type}:${e.id}'};
    expect(ids4, {'todo:$oldTodoId'});
    expect(page4.hasMore, isFalse);
    expect(page4.nextBeforeDate, isNull);

    // 汇总所有页：无重复、无遗漏
    final all = [...page1.entries, ...page2.entries, ...page3.entries, ...page4.entries];
    expect(all.length, 6 + 1 + 1 + 1);
    expect(all.map((e) => '${e.type}:${e.id}').toSet().length, all.length);
    await db.close();
  });

  test('时间轴：空库返回空且无更多；只有旧数据时首屏自动回退到最近日期窗口', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final repo = TimelineRepository(db, clock);
    final empty = await repo.loadInitial();
    expect(empty.entries, isEmpty);
    expect(empty.hasMore, isFalse);
    expect(empty.nextBeforeDate, isNull);
    expect(await repo.loadAllTags(), isEmpty);

    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final oldId = await ledger.createTransaction(
      kind: 'expense', amountCents: 900, occurredAt: DateTime(2025, 3, 5, 10), note: '很久以前', tags: ['旧'],
    );
    final page = await repo.loadInitial();
    expect(page.entries.length, 1);
    expect(page.entries.single.id, oldId);
    expect(page.entries.single.title, '很久以前');
    expect(page.hasMore, isFalse);
    expect(page.nextBeforeDate, isNull);
    await db.close();
  });
}