import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_audit_service.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/data/tools_registry.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/repayment/data/repayment_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late TagService tags;
  late LedgerRepository ledger;
  late TodoRepository todo;
  late JournalRepository journal;
  late AiToolExecutor exec;
  late AiAuditService audit;
  late List<String> postCommits;

  setUp(() {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    todo = TodoRepository(db, clock, tags);
    journal = JournalRepository(db, clock, tags);
    postCommits = [];
    exec = AiToolExecutor(
      db: db,
      clock: clock,
      tags: tags,
      ledger: ledger,
      todo: todo,
      journal: journal,
      onPostCommit: (tool, hook, type, id) => postCommits.add('$tool:$hook:$type:$id'),
    );
    audit = AiAuditService(db: db, clock: clock, ledger: ledger, todo: todo, journal: journal);
  });

  tearDown(() async => db.close());

  group('tools_registry 红线', () {
    test('不含 delete/auth/permission 工具，所有工具名不为红线词', () {
      for (final spec in aiToolRegistry) {
        expect(aiToolNameIsRedLine(spec.name), isFalse, reason: spec.name);
      }
      expect(aiToolRegistry.any((s) => s.entityType == 'auth'), isFalse);
      expect(aiToolByName('deleteTransaction'), isNull);
      expect(aiToolByName('authLogin'), isNull);
    });

    test('白名单字段均合法；不含通用禁止字段与关联字段', () {
      for (final spec in aiToolRegistry) {
        for (final f in spec.allowedFields) {
          expect(aiFieldRejection(spec, f), isNull, reason: '${spec.name}.$f');
          expect(aiForbiddenFields.contains(f), isFalse);
        }
      }
      final ct = aiToolByName('createTransaction')!;
      for (final f in ['subtype', 'refund_of_id', 'credit_card_bill_id', 'source', 'ai_generated', 'status', 'deleted_at']) {
        expect(aiFieldRejection(ct, f), isNotNull, reason: f);
      }
      final uta = aiToolByName('updateTransactionAmount')!;
      expect(uta.allowedFields, ['amount_cents']);
      expect(aiFieldRejection(uta, 'kind'), isNotNull);
      expect(aiFieldRejection(uta, 'credit_card_bill_id'), isNotNull);
    });

    test('字段→副作用映射：due_at 带重置提醒；金额带预算重算；tags 带字典同步', () {
      final ut = aiToolByName('updateTodo')!;
      expect(ut.sideEffects, containsAll(['resetReminded', 'rescheduleReminder', 'tagServiceSync']));
      final uta = aiToolByName('updateTransactionAmount')!;
      expect(uta.sideEffects, containsAll(['recalcBudget', 'recalcBudgetAlert']));
      expect(uta.postCommitHooks, ['enqueueEmbedding']);
      final ct = aiToolByName('createTransaction')!;
      expect(ct.sideEffects, containsAll(['validateDateConsistency', 'validateCategory', 'tagServiceSync', 'budgetCheck']));
      expect(ct.postCommitHooks, ['enqueueEmbedding']);
      final cj = aiToolByName('createJournal')!;
      expect(cj.sideEffects, containsAll(['journalUpsertForDate', 'tagServiceSync']));
      final ub = aiToolByName('upsertBudget')!;
      expect(ub.sideEffects, containsAll(['budgetResetAlert', 'budgetCheck']));
    });
  });

  group('AiToolExecutor', () {
    test('createTransaction：剥离禁止字段，强制 source=ai / subtype=plain，写审计与副作用', () async {
      final res = await exec.execute('createTransaction', {
        'kind': 'expense',
        'amount_cents': 3000,
        'note': '午饭',
        'tags_json': ['日常'],
        'local_date': '2026-12-18',
        'source': 'manual',
        'ai_generated': false,
        'status': 'paid',
        'deleted_at': 123,
        'subtype': 'repayable',
        'refund_of_id': 9,
        'credit_card_bill_id': 8,
      });
      expect(res.action, 'create');
      expect(res.entityType, 'transaction');
      expect(res.strippedFields, containsAll(['source', 'ai_generated', 'status', 'deleted_at', 'subtype', 'refund_of_id', 'credit_card_bill_id']));

      final txn = (await ledger.getById(res.entityId))!;
      expect(txn.kind, 'expense');
      expect(txn.subtype, 'plain');
      expect(txn.amountCents, 3000);
      expect(txn.source, 'ai');
      expect(txn.aiGenerated, isTrue);
      expect(txn.localDate, '2026-12-18');
      expect(tagServiceDecode(txn.tagsJson), ['日常']);
      expect(await tags.allNames(), contains('日常'));

      final audits = await db.select(db.aiAuditLogs).get();
      expect(audits, hasLength(1));
      expect(audits.first.actor, 'ai');
      expect(audits.first.action, 'create');
      expect(audits.first.entityType, 'transaction');
      expect(postCommits, contains('createTransaction:enqueueEmbedding:transaction:${res.entityId}'));
    });

    test('createTransaction：禁止 transfer；日期/分类校验', () async {
      expect(
        () => exec.execute('createTransaction', {'kind': 'transfer', 'amount_cents': 100, 'local_date': '2026-12-18'}),
        throwsA(isA<AiToolViolation>()),
      );
      expect(
        () => exec.execute('createTransaction', {
          'kind': 'expense',
          'amount_cents': 100,
          'occurred_at': DateTime(2026, 12, 18, 9).millisecondsSinceEpoch,
          'local_date': '2026-12-17',
        }),
        throwsA(isA<AiToolViolation>()),
      );
      expect(
        () => exec.execute('createTransaction', {'kind': 'expense', 'amount_cents': 100, 'local_date': '2026-12-18', 'category_id': 999}),
        throwsA(isA<AiToolViolation>()),
      );
      expect(
        () => exec.execute('createTransaction', {'kind': 'expense', 'amount_cents': 0, 'local_date': '2026-12-18'}),
        throwsA(isA<AiToolViolation>()),
      );
    });

    test('updateTransactionAmount：仅改金额；回本项金额拒绝（RFC-007）', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: '午饭');
      clock.advance(const Duration(seconds: 1));
      final res = await exec.execute('updateTransactionAmount', {'amount_cents': 3500, 'kind': 'income', 'status': 'x'}, targetId: id);
      expect(res.action, 'update');
      expect(res.strippedFields, containsAll(['kind', 'status']));
      expect((await ledger.getById(id))!.amountCents, 3500);
      expect((await ledger.getById(id))!.kind, 'expense');

      // 回本项：拒绝改金额
      final repayTxn = await ledger.createTransaction(kind: 'expense', amountCents: 1000, occurredAt: clock.now());
      final repayment = RepaymentRepository(db, clock);
      await repayment.create(transactionId: repayTxn, mode: 'by_uses', expectedUses: 4, startDate: '2026-12-01');
      expect(
        () => exec.execute('updateTransactionAmount', {'amount_cents': 2000}, targetId: repayTxn),
        throwsA(isA<AiToolViolation>()),
      );
      expect((await ledger.getById(repayTxn))!.amountCents, 1000);
    });

    test('createJournal：当天已有日记则追加合并（不新建，action=update）', () async {
      final r1 = await exec.execute('createJournal', {'content': '第一段', 'local_date': '2026-12-18', 'tags_json': ['日常']});
      expect(r1.action, 'create');
      final j1 = (await journal.getByDate('2026-12-18'))!;
      expect(j1.source, 'ai');
      expect(j1.aiGenerated, isTrue);

      clock.advance(const Duration(seconds: 1));
      final r2 = await exec.execute('createJournal', {'content': '第二段', 'local_date': '2026-12-18'});
      expect(r2.action, 'update');
      expect(r2.entityId, r1.entityId);
      final rows = await db.select(db.journals).get();
      expect(rows, hasLength(1));
      expect(rows.first.content, '第一段\n\n第二段');

      final audits = await audit.listAudits(entityType: 'journal');
      expect(audits.map((a) => a.action).toSet(), {'create', 'update'});

      expect(
        () => exec.execute('createJournal', {'content': 'x', 'local_date': '2026/12/18'}),
        throwsA(isA<AiToolViolation>()),
      );
    });

    test('createTodo / updateTodo：禁止字段被剥离；改 due_at 重置 reminded', () async {
      final due1 = DateTime(2026, 12, 20, 9).millisecondsSinceEpoch;
      final due2 = DateTime(2026, 12, 21, 9).millisecondsSinceEpoch;
      final res = await exec.execute('createTodo', {
        'title': '交水电费',
        'due_at': due1,
        'tags_json': ['生活'],
        'done': true,
        'reminded': 123,
        'status': 'x',
      });
      expect(res.strippedFields, containsAll(['done', 'reminded', 'status']));
      final row = await (db.select(db.todos)..where((t) => t.id.equals(res.entityId))).getSingle();
      expect(row.done, isFalse);
      expect(row.reminded, isNull);
      expect(row.dueAt, due1);

      await (db.update(db.todos)..where((t) => t.id.equals(res.entityId))).write(const TodosCompanion(reminded: Value(999)));
      clock.advance(const Duration(seconds: 1));
      clock.advance(const Duration(seconds: 1));
      final upd = await exec.execute('updateTodo', {'title': '交电费', 'due_at': due2, 'done': true}, targetId: res.entityId);
      expect(upd.strippedFields, ['done']);
      final after = await (db.select(db.todos)..where((t) => t.id.equals(res.entityId))).getSingle();
      expect(after.title, '交电费');
      expect(after.dueAt, due2);
      expect(after.reminded, isNull);
      expect(after.done, isFalse);

      expect(
        () => exec.execute('updateTodo', {'title': '  '}, targetId: res.entityId),
        throwsA(isA<AiToolViolation>()),
      );
    });

    test('upsertBudget：越白名单字段剥离；新增/修改走统一入口并写审计', () async {
      final r1 = await exec.execute('upsertBudget', {'month': '2026-12', 'category_id': 0, 'limit_cents': 10000, 'status': 'x'});
      expect(r1.action, 'create');
      expect(r1.strippedFields, ['status']);
      expect(r1.entityType, 'budget');
      final b1 = (await db.select(db.budgets).get()).single;
      expect(b1.limitCents, 10000);
      expect(b1.categoryId, 0);

      clock.advance(const Duration(seconds: 1));
      final r2 = await exec.execute('upsertBudget', {'month': '2026-12', 'category_id': 0, 'limit_cents': 12000});
      expect(r2.action, 'update');
      expect(r2.entityId, r1.entityId);
      final b2 = (await db.select(db.budgets).get()).single;
      expect(b2.limitCents, 12000);

      expect(
        () => exec.execute('upsertBudget', {'month': '2026-12', 'category_id': 0, 'limit_cents': 0}),
        throwsA(isA<AiToolViolation>()),
      );
    });
  });

  group('AiAuditService 回滚', () {
    test('回滚 AI create = 用户触发软删（流水/待办/日记）', () async {
      final r = await exec.execute('createTransaction', {'kind': 'expense', 'amount_cents': 3000, 'local_date': '2026-12-18'});
      final out = await audit.rollback(r.auditId);
      expect(out.status, 'rolled_back');
      expect((await ledger.getById(r.entityId))!.deletedAt, isNotNull);

      final t = await exec.execute('createTodo', {'title': '待办'});
      final outT = await audit.rollback(t.auditId);
      expect(outT.status, 'rolled_back');
      final todoRow = await (db.select(db.todos)..where((x) => x.id.equals(t.entityId))).getSingle();
      expect(todoRow.deletedAt, isNotNull);

      final j = await exec.execute('createJournal', {'content': '草稿', 'local_date': '2026-12-18'});
      final outJ = await audit.rollback(j.auditId);
      expect(outJ.status, 'rolled_back');
      expect(await journal.getByDate('2026-12-18'), isNull);
    });

    test('回滚 AI update：无冲突时完整恢复；有后续修改时拒绝并给可恢复字段', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      clock.advance(const Duration(seconds: 1));
      final r = await exec.execute('updateTransactionAmount', {'amount_cents': 3500}, targetId: id);
      final ok = await audit.rollback(r.auditId);
      expect(ok.status, 'rolled_back');
      expect((await ledger.getById(id))!.amountCents, 3000);

      // 再次 AI 改金额，然后用户也改金额 → 冲突且无可恢复字段
      clock.advance(const Duration(seconds: 1));
      final r2 = await exec.execute('updateTransactionAmount', {'amount_cents': 4000}, targetId: id);
      clock.advance(const Duration(seconds: 1));
      final txn = (await ledger.getById(id))!;
      await ledger.updateTransaction(id: id, amountCents: 5000);
      final conflict = await audit.rollback(r2.auditId);
      expect(conflict.status, 'conflict');
      expect(conflict.restorableFields, isEmpty);
      expect((await ledger.getById(id))!.amountCents, 5000);
      expect(txn.amountCents, 4000);
    });

    test('部分回滚：仅恢复未被后续修改的字段', () async {
      final due1 = DateTime(2026, 12, 20, 9).millisecondsSinceEpoch;
      final due2 = DateTime(2026, 12, 21, 9).millisecondsSinceEpoch;
      final todoId = await todo.create(title: 'A', dueAt: DateTime.fromMillisecondsSinceEpoch(due1), note: 'n');
      clock.advance(const Duration(seconds: 1));
      final r = await exec.execute('updateTodo', {'title': 'B', 'due_at': due2}, targetId: todoId);
      // 用户随后修改了 title（due 仍等于 AI 写入值）
      clock.advance(const Duration(seconds: 1));
      await todo.update(id: todoId, title: 'C');
      final conflict = await audit.rollback(r.auditId);
      expect(conflict.status, 'conflict');
      expect(conflict.restorableFields, ['due_at']);

      clock.advance(const Duration(seconds: 1));
      final partial = await audit.rollback(r.auditId, fields: ['due_at']);
      expect(partial.status, 'rolled_back');
      expect(partial.appliedFields, ['due_at']);
      final row = await (db.select(db.todos)..where((t) => t.id.equals(todoId))).getSingle();
      expect(row.dueAt, due1);
      expect(row.title, 'C');
    });

    test('回滚日记追加与预算上限', () async {
      await journal.saveForDate(date: '2026-12-18', content: '原文');
      clock.advance(const Duration(seconds: 1));
      final r = await exec.execute('createJournal', {'content': '追加', 'local_date': '2026-12-18'});
      expect(r.action, 'update');
      clock.advance(const Duration(seconds: 1));
      final out = await audit.rollback(r.auditId);
      expect(out.status, 'rolled_back');
      expect((await journal.getByDate('2026-12-18'))!.content, '原文');

      await ledger.upsertBudget(month: '2026-12', categoryId: 0, limitCents: 10000);
      clock.advance(const Duration(seconds: 1));
      final rb = await exec.execute('upsertBudget', {'month': '2026-12', 'category_id': 0, 'limit_cents': 12000});
      final outB = await audit.rollback(rb.auditId);
      expect(outB.status, 'rolled_back');
      expect((await db.select(db.budgets).get()).single.limitCents, 10000);
    });

    test('非 AI 审计记录不可通过此入口回滚', () async {
      final id = await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now());
      final audits = await db.select(db.aiAuditLogs).get();
      final manual = audits.firstWhere((a) => a.entityId == id && a.actor == 'user');
      final out = await audit.rollback(manual.id);
      expect(out.status, 'forbidden');
      expect((await ledger.getById(id))!.deletedAt, isNull);
    });
  });
}

List<String> tagServiceDecode(String json) => TagService.decode(json);
