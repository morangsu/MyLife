import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_audit_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_history.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _FixedClient implements AiClient {
  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    return const AiModelResponse(
      reply: '好的，将记一笔午饭 ¥30.00。',
      actions: [
        AiToolCall(
          tool: 'createTransaction',
          args: {'kind': 'expense', 'amount_cents': 3000, 'note': '午饭', 'local_date': '2026-12-18'},
        ),
      ],
    );
  }
}

void main() {
  group('AiChatHistoryStore', () {
    test('保存/读取/截断到 maxEntries/清空；损坏数据降级为空', () async {
      final kv = MemoryKeyValueStore();
      final store = AiChatHistoryStore(kv, maxEntries: 3);
      await store.save([
        for (var i = 1; i <= 5; i++) AiChatHistoryEntry(fromUser: i.isOdd, text: '消息 $i'),
      ]);
      final loaded = await store.load();
      expect(loaded.map((e) => e.text).toList(), ['消息 3', '消息 4', '消息 5']);
      expect(loaded.first.fromUser, isTrue);
      expect(loaded[1].fromUser, isFalse);

      await store.clear();
      expect(await store.load(), isEmpty);

      await kv.write(AiChatHistoryStore.key, '{not json');
      expect(await store.load(), isEmpty);

      await kv.write(AiChatHistoryStore.key, '[]');
      expect(await store.load(), isEmpty);
    });
  });

  test('AiConfig.confirmWrites 默认 false，可持久化', () async {
    final store = AiConfigStore(MemoryKeyValueStore());
    expect((await store.loadConfig()).confirmWrites, isFalse);
    await store.saveConfig(const AiConfig(confirmWrites: true));
    expect((await store.loadConfig()).confirmWrites, isTrue);
  });

  group('AI 写操作二次确认（RFC-014）', () {
    late AppDatabase db;
    late FakeClock clock;
    late TagService tags;
    late LedgerRepository ledger;
    late TodoRepository todo;
    late JournalRepository journal;
    late AiToolExecutor executor;
    late AiAuditService audit;
    late AiConfigStore store;
    late AiChatService service;

    setUp(() async {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 12));
      tags = TagService(db);
      ledger = LedgerRepository(db, clock, tags);
      todo = TodoRepository(db, clock, tags);
      journal = JournalRepository(db, clock, tags);
      executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: todo, journal: journal);
      audit = AiAuditService(db: db, clock: clock, ledger: ledger, todo: todo, journal: journal);
      store = AiConfigStore(MemoryKeyValueStore());
      await store.saveApiKey('sk-test');
      service = AiChatService(executor: executor, store: store, clientFactory: (c, k) => _FixedClient());
    });

    tearDown(() async => db.close());

    test('开启二次确认：send 不落库，返回 pendingActions；确认执行后才写入并产生审计', () async {
      await store.saveConfig(const AiConfig(confirmWrites: true));
      final reply = await service.send('午饭 30');
      expect(reply.actions, isEmpty);
      expect(reply.pendingActions, hasLength(1));
      expect(reply.pendingActions.first.tool, 'createTransaction');
      expect(await db.select(db.transactions).get(), isEmpty, reason: '确认前不得落库');
      expect(await db.select(db.aiAuditLogs).get(), isEmpty);

      final outcomes = await service.executeActions(reply.pendingActions);
      expect(outcomes, hasLength(1));
      expect(outcomes.first.ok, isTrue);
      expect(outcomes.first.auditId, isNotNull);
      final txns = await db.select(db.transactions).get();
      expect(txns, hasLength(1));
      expect(txns.first.source, 'ai');
      expect(txns.first.amountCents, 3000);

      final undo = await audit.rollback(outcomes.first.auditId!);
      expect(undo.status, 'rolled_back');
      expect((await ledger.getById(txns.first.id))!.deletedAt, isNotNull);
    });

    test('默认关闭二次确认：send 直接执行写入', () async {
      final reply = await service.send('午饭 30');
      expect(reply.pendingActions, isEmpty);
      expect(reply.actions, hasLength(1));
      expect(reply.actions.first.ok, isTrue);
      expect(await db.select(db.transactions).get(), hasLength(1));
    });

    test('executeActions：未注册/删除动作被拒绝，不产生写入', () async {
      final outcomes = await service.executeActions(const [
        AiToolCall(tool: 'deleteTransaction', args: {'target_id': 1}),
        AiToolCall(tool: 'authLogin', args: {'token': 'x'}),
      ]);
      expect(outcomes, hasLength(2));
      expect(outcomes.every((o) => !o.ok), isTrue);
      expect(outcomes[0].message, contains('工具未注册'));
      expect(outcomes[1].message, contains('工具未注册'));
      expect(await db.select(db.transactions).get(), isEmpty);
    });
  });
}
