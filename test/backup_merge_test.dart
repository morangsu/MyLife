import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';
import 'package:path/path.dart' as p;

Future<Map<String, dynamic>> dumpTables(AppDatabase db) async => {
  'transactions': [for (final r in await db.select(db.transactions).get()) r.toJson()],
  'categories': [for (final r in await db.select(db.categories).get()) r.toJson()],
  'repayable_items': [for (final r in await db.select(db.repayableItems).get()) r.toJson()],
  'usage_logs': [for (final r in await db.select(db.usageLogs).get()) r.toJson()],
  'subscriptions': [for (final r in await db.select(db.subscriptions).get()) r.toJson()],
  'insurances': [for (final r in await db.select(db.insurances).get()) r.toJson()],
  'invoices': [for (final r in await db.select(db.invoices).get()) r.toJson()],
  'credit_cards': [for (final r in await db.select(db.creditCards).get()) r.toJson()],
  'credit_card_bills': [for (final r in await db.select(db.creditCardBills).get()) r.toJson()],
  'budgets': [for (final r in await db.select(db.budgets).get()) r.toJson()],
  'budget_alerts': [for (final r in await db.select(db.budgetAlerts).get()) r.toJson()],
  'todos': [for (final r in await db.select(db.todos).get()) r.toJson()],
  'todo_subtasks': [for (final r in await db.select(db.todoSubtasks).get()) r.toJson()],
  'journals': [for (final r in await db.select(db.journals).get()) r.toJson()],
  'tags': [for (final r in await db.select(db.tags).get()) r.toJson()],
  'embeddings': [for (final r in await db.select(db.embeddings).get()) r.toJson()],
  'ai_audit_logs': [for (final r in await db.select(db.aiAuditLogs).get()) r.toJson()],
  'sync_state': [for (final r in await db.select(db.syncStates).get()) r.toJson()],
};

Future<File> writeBackupFile(Map<String, dynamic> payload) async {
  final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
  final archive = Archive();
  archive.addFile(ArchiveFile('data.json', bytes.length, bytes));
  final zip = ZipEncoder().encode(archive);
  final file = File(p.join(Directory.systemTemp.path, 'mylife_merge_${DateTime.now().microsecondsSinceEpoch}.zip'));
  await file.writeAsBytes(zip);
  return file;
}

void main() {
  test('mergeBackup：去重合并（流水/分类/发票/待办+子任务/预算/日记）+ 幂等；字段新值保留', () async {
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final source = AppDatabase.memory();
    final target = AppDatabase.memory();
    final sTags = TagService(source);
    final tTags = TagService(target);
    final sLedger = LedgerRepository(source, clock, sTags);
    final tLedger = LedgerRepository(target, clock, tTags);
    await sLedger.addCategory('餐饮');
    await tLedger.addCategory('餐饮');
    final sCat = await sLedger.addCategory('交通');
    final sTodo = TodoRepository(source, clock, sTags);
    final tTodo = TodoRepository(target, clock, tTags);
    final sJournal = JournalRepository(source, clock, sTags);
    final tJournal = JournalRepository(target, clock, tTags);
    // 源数据
    final srcTxn1 = await sLedger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: DateTime(2026, 12, 18, 12), note: '午饭', categoryId: sCat);
    await source.into(source.invoices).insert(InvoicesCompanion.insert(transactionId: Value(srcTxn1), invoiceNo: const Value('INV-1'), seller: const Value('面馆'), imagePath: const Value('images/a.png'), imageSha256: const Value('hash1')));
    await sLedger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: DateTime(2026, 12, 19, 12), note: '源独有', tags: const ['合并']);
    await sJournal.saveForDate(date: '2026-12-18', content: '源日记-同日期');
    await sJournal.saveForDate(date: '2026-12-19', content: '源日记2', mood: 'happy', energy: 4);
    final srcTodoId = await sTodo.create(title: '源待办', dueAt: DateTime(2026, 12, 20, 9), note: '源备注', repeatRule: 'weekly');
    await sTodo.addSubtask(srcTodoId, '子1');
    await sLedger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 10000);
    await sLedger.upsertBudget(month: '2026-11', categoryId: 0, limitCents: 8000);
    // 目标数据（含与源重复的一条流水、同日期日记、同月预算、同名分类、同待办以外的一条）
    await tLedger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: DateTime(2026, 12, 18, 12), note: '午饭');
    await tLedger.createTransaction(kind: 'expense', amountCents: 2500, occurredAt: DateTime(2026, 12, 17, 12), note: '目标独有');
    await tJournal.saveForDate(date: '2026-12-18', content: '目标日记');
    await tTodo.create(title: '目标待办');
    await tLedger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 5000);

    final file = await writeBackupFile({'schema_version': 2, 'exported_at': 0, 'tables': await dumpTables(source)});
    final backup = BackupService(target, clock);
    final report = await backup.mergeBackup(file);
    expect(report, contains('合并完成'));
    expect(report, contains('新增 1 条流水（跳过重复 1）'));
    // 分类按名称复用，不新增
    expect(await target.select(target.categories).get(), hasLength(2));
    // 流水 3 条；源流水分类映射到目标同名分类
    final txns = await target.select(target.transactions).get();
    expect(txns, hasLength(3));
    final srcUnique = txns.firstWhere((t) => t.note == '源独有');
    expect(srcUnique.tagsJson, '["合并"]');
    expect(srcUnique.categoryId, isNull);
    final lunch = txns.firstWhere((t) => t.note == '午饭');
    // 发票并入被跳过的重复流水（映射到目标已有流水）
    final invs = await target.select(target.invoices).get();
    expect(invs, hasLength(1));
    expect(invs.single.transactionId, lunch.id);
    expect(invs.single.invoiceNo, 'INV-1');
    expect(invs.single.imageSha256, 'hash1');
    // 标签字典合并
    expect((await target.select(target.tags).get()).map((e) => e.name), contains('合并'));
    // 日记：同日期跳过，另一天新增且保留心情/精力
    final journals = await target.select(target.journals).get();
    expect(journals, hasLength(2));
    expect(journals.firstWhere((j) => j.localDate == '2026-12-18').content, '目标日记');
    final j2 = journals.firstWhere((j) => j.localDate == '2026-12-19');
    expect(j2.content, '源日记2');
    expect(j2.mood, 'happy');
    expect(j2.energy, 4);
    // 待办 + 子任务（保留重复规则）
    final todos = await target.select(target.todos).get();
    expect(todos, hasLength(2));
    final mergedTodo = todos.firstWhere((t) => t.title == '源待办');
    expect(mergedTodo.repeatRule, 'weekly');
    final subs = await target.select(target.todoSubtasks).get();
    expect(subs, hasLength(1));
    expect(subs.single.todoId, mergedTodo.id);
    expect(subs.single.title, '子1');
    // 预算：同月跳过，另一个月新增
    final budgets = await target.select(target.budgets).get();
    expect(budgets, hasLength(2));
    expect(budgets.firstWhere((b) => b.month == '2026-12').limitCents, 5000);
    expect(budgets.firstWhere((b) => b.month == '2026-11').limitCents, 8000);
    // 幂等：再次合并全部跳过
    final report2 = await backup.mergeBackup(file);
    expect(report2, contains('新增 0 条流水（跳过重复 2）'));
    expect(await target.select(target.transactions).get(), hasLength(3));
    expect(await target.select(target.journals).get(), hasLength(2));
    expect(await target.select(target.todos).get(), hasLength(2));
    expect(await target.select(target.todoSubtasks).get(), hasLength(1));
    expect(await target.select(target.budgets).get(), hasLength(2));
    expect(await target.select(target.invoices).get(), hasLength(1));

    // 整库替换恢复：新字段与子任务保留
    final replaced = AppDatabase.memory();
    final rep = await BackupService(replaced, clock).importBackup(file);
    expect(rep, contains('恢复完成'));
    final rj = (await replaced.select(replaced.journals).get()).firstWhere((j) => j.localDate == '2026-12-19');
    expect(rj.mood, 'happy');
    expect(rj.energy, 4);
    expect((await replaced.select(replaced.todos).get()).single.repeatRule, 'weekly');
    expect((await replaced.select(replaced.todoSubtasks).get()).single.title, '子1');
    expect((await replaced.select(replaced.invoices).get()).single.imageSha256, 'hash1');
    await file.delete();
    await source.close();
    await target.close();
    await replaced.close();
  });
}
