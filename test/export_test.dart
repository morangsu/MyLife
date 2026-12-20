import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/export_service.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late LedgerRepository ledger;
  late ExportService export;
  late Directory tmp;
  late int catId;

  setUp(() async {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    tmp = await Directory.systemTemp.createTemp('mylife_export_test_');
    export = ExportService(db, clock, docsDirProvider: () async => tmp);
    catId = await ledger.addCategory('餐饮');
    await ledger.createTransaction(kind: 'expense', amountCents: 3550, categoryId: catId, occurredAt: DateTime(2026, 12, 18, 13, 5), note: '超市, "小票"', tags: const ['日常']);
    await ledger.createTransaction(kind: 'income', amountCents: 500000, occurredAt: DateTime(2026, 12, 1, 9), note: '工资');
    await ledger.createTransaction(kind: 'transfer', subtype: 'credit_card_repayment', amountCents: 20000, occurredAt: DateTime(2026, 12, 10, 10), note: '还款');
    final dead = await ledger.createTransaction(kind: 'expense', amountCents: 999, occurredAt: DateTime(2026, 12, 5, 10), note: '已删除记录');
    await ledger.softDeleteTransaction(dead);
    final todo = TodoRepository(db, clock, tags);
    final tid = await todo.create(title: '写周报', dueAt: DateTime(2026, 12, 20, 9), note: '提交给组长', repeatRule: 'weekly');
    await todo.addSubtask(tid, '整理数据');
    final journal = JournalRepository(db, clock, tags);
    await journal.saveForDate(date: '2026-12-18', content: '今天很充实', tags: const ['日常']);
  });

  tearDown(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('CSV：表头/转义/金额与分类，排除软删', () async {
    final csv = await export.build(ExportFormat.csv);
    final lines = csv.trim().split('\n');
    expect(lines.first, 'date,time,kind,subtype,amount_cents,amount,category,tags,note,source,ai_generated');
    expect(lines, hasLength(4));
    expect(csv, contains('2026-12-18,13:05,expense,plain,3550,35.50,餐饮,日常,"超市, ""小票""",manual,0'));
    expect(csv, contains('2026-12-01,09:00,income,plain,500000,5000.00,,,工资,manual,0'));
    expect(csv, contains('2026-12-10,10:00,transfer,credit_card_repayment,20000,200.00,,,还款,manual,0'));
    expect(csv, isNot(contains('已删除记录')));
    expect(csv, isNot(contains('999')));
  });

  test('Beancount：复式分录/元数据/转账映射，排除软删', () async {
    final bc = await export.build(ExportFormat.beancount);
    expect(bc, contains('option "operating_currency" "CNY"'));
    expect(bc, contains('2026-12-18 * "超市, \\"小票\\""'));
    expect(bc, contains('category_name: "餐饮"'));
    expect(bc, contains('mylife_kind: "expense"'));
    expect(bc, contains('tags: "日常"'));
    expect(bc, contains('Expenses:Category-$catId  35.50 CNY'));
    expect(bc, contains('Assets:Wallet  -35.50 CNY'));
    expect(bc, contains('2026-12-01 * "工资"'));
    expect(bc, contains('Assets:Wallet  5000.00 CNY'));
    expect(bc, contains('Income:General  -5000.00 CNY'));
    expect(bc, contains('2026-12-10 * "还款"'));
    expect(bc, contains('Liabilities:CreditCard  200.00 CNY'));
    expect(bc, isNot(contains('已删除记录')));
  });

  test('Markdown：日记/待办/流水表，含截止与重复信息', () async {
    final md = await export.build(ExportFormat.markdown);
    expect(md, contains('# MyLife 数据导出'));
    expect(md, contains('### 2026-12-18'));
    expect(md, contains('今天很充实'));
    expect(md, contains('## 待办'));
    expect(md, contains('- [ ] 写周报（截止 2026-12-20）（重复：weekly）'));
    expect(md, contains('  - 提交给组长'));
    expect(md, contains('## 流水'));
    expect(md, contains('| 2026-12-18 | 支出 | ¥35.50 | 餐饮 | 超市, "小票" | manual |'));
    expect(md, contains('| 2026-12-10 | 转账 | ¥200.00 |  | 还款 | manual |'));
    expect(md, isNot(contains('已删除记录')));
  });

  test('exportToFile：写入 exports/ 目录且内容一致', () async {
    final f = await export.exportToFile(ExportFormat.csv);
    expect(f.existsSync(), isTrue);
    expect(f.path, contains('exports'));
    expect(f.path.endsWith('.csv'), isTrue);
    expect(f.readAsStringSync(), await export.build(ExportFormat.csv));
    final f2 = await export.exportToFile(ExportFormat.beancount);
    expect(f2.path.endsWith('.beancount'), isTrue);
    final f3 = await export.exportToFile(ExportFormat.markdown);
    expect(f3.path.endsWith('.md'), isTrue);
  });
}
