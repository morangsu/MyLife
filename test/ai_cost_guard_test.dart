import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_cost_guard.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _CountingClient implements AiClient {
  final List<List<AiChatMessage>> calls = [];
  AiModelResponse Function(List<AiChatMessage>) respond = (_) => const AiModelResponse(reply: '好的', actions: []);

  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    calls.add(messages);
    return respond(messages);
  }
}

void main() {
  test('AiCostGuard：输入截断、限流与缓存（只缓存无写操作回复）', () {
    var now = DateTime(2026, 12, 18, 12);
    final guard = AiCostGuard(maxRequestsPerMinute: 2, maxUserChars: 10, cacheTtl: const Duration(seconds: 60), now: () => now);
    expect(guard.sanitizeUserText('  123456789012345  '), '1234567890');

    expect(guard.checkRateLimit(), isNull);
    expect(guard.checkRateLimit(), isNull);
    expect(guard.checkRateLimit(), contains('频繁'));
    now = now.add(const Duration(seconds: 61));
    expect(guard.checkRateLimit(), isNull);

    const reply = AiModelResponse(reply: 'hi', actions: []);
    guard.putCache('k', reply);
    expect(guard.cached('k')?.reply, 'hi');
    expect(guard.cacheHits, 1);
    now = now.add(const Duration(seconds: 61));
    expect(guard.cached('k'), isNull);

    guard.putCache('withAction', const AiModelResponse(reply: 'x', actions: [AiToolCall(tool: 'createTodo', args: {})]));
    expect(guard.cached('withAction'), isNull);
  });

  group('AiChatService × AiCostGuard', () {
    late AppDatabase db;
    late FakeClock clock;
    late LedgerRepository ledger;
    late TodoRepository todo;
    late JournalRepository journal;
    late AiToolExecutor executor;
    late AiConfigStore store;

    setUp(() async {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 12));
      final tags = TagService(db);
      ledger = LedgerRepository(db, clock, tags);
      todo = TodoRepository(db, clock, tags);
      journal = JournalRepository(db, clock, tags);
      executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: todo, journal: journal);
      store = AiConfigStore(MemoryKeyValueStore());
      await store.saveApiKey('sk-test');
    });

    tearDown(() async => db.close());

    test('相同无副作用请求命中缓存不重复调用；输入超长被截断；限流时降级提示', () async {
      final guard = AiCostGuard(maxRequestsPerMinute: 10, maxUserChars: 8, cacheTtl: const Duration(seconds: 60), now: () => clock.now());
      final client = _CountingClient();
      final service = AiChatService(executor: executor, store: store, clientFactory: (c, k) => client, costGuard: guard);

      final r1 = await service.send('你好呀你好呀你好呀');
      expect(r1.reply, '好的');
      expect(client.calls, hasLength(1));
      expect(client.calls.first.last.content.length, 8);

      final r2 = await service.send('你好呀你好呀你好呀');
      expect(r2.reply, '好的');
      expect(client.calls, hasLength(1), reason: '60 秒内相同输入应命中缓存');

      clock.advance(const Duration(seconds: 61));
      await service.send('你好呀你好呀你好呀');
      expect(client.calls, hasLength(2), reason: '缓存过期后重新请求');
    });

    test('限流（每分钟上限 1 次）：第二次不同请求直接降级提示，不调用客户端', () async {
      final guard = AiCostGuard(maxRequestsPerMinute: 1, now: () => clock.now());
      final client = _CountingClient();
      final service = AiChatService(executor: executor, store: store, clientFactory: (c, k) => client, costGuard: guard);
      final r1 = await service.send('第一个问题');
      expect(r1.fallback, isFalse);
      final r2 = await service.send('第二个问题');
      expect(r2.fallback, isTrue);
      expect(r2.reply, contains('频繁'));
      expect(client.calls, hasLength(1));
    });

    test('有写操作的回复不进入缓存：相同请求再次执行会重新调用模型并写审计', () async {
      final guard = AiCostGuard(maxRequestsPerMinute: 10, now: () => clock.now());
      final client = _CountingClient()
        ..respond = (_) => const AiModelResponse(
              reply: '已完成',
              actions: [AiToolCall(tool: 'createTodo', args: {'title': '交水电费'})],
            );
      final service = AiChatService(executor: executor, store: store, clientFactory: (c, k) => client, costGuard: guard);
      await service.send('加个待办交水电费');
      await service.send('加个待办交水电费');
      expect(client.calls, hasLength(2));
      expect(await db.select(db.todos).get(), hasLength(2));
    });
  });
}
