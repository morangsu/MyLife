import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_cost_guard.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/data/ai_usage_store.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _UsageClient implements AiClient {
  int calls = 0;
  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    calls++;
    return const AiModelResponse(
      reply: '好的',
      actions: [],
      usage: AiUsage(promptTokens: 20, completionTokens: 10, totalTokens: 30),
    );
  }
}

void main() {
  group('AiUsageStore', () {
    test('初始为 0；累计 add（含 usage 缺失）；持久化读取；清空；损坏数据降级', () async {
      final kv = MemoryKeyValueStore();
      final store = AiUsageStore(kv);
      var t = await store.load();
      expect([t.requests, t.promptTokens, t.completionTokens, t.totalTokens], [0, 0, 0, 0]);

      t = await store.add(const AiUsage(promptTokens: 100, completionTokens: 50, totalTokens: 150));
      expect([t.requests, t.promptTokens, t.completionTokens, t.totalTokens], [1, 100, 50, 150]);
      t = await store.add(null);
      expect([t.requests, t.promptTokens, t.completionTokens, t.totalTokens], [2, 100, 50, 150]);

      final reloaded = await AiUsageStore(kv).load();
      expect(reloaded.requests, 2);
      expect(reloaded.totalTokens, 150);

      await store.clear();
      expect((await store.load()).requests, 0);

      await kv.write(AiUsageStore.key, '{broken');
      expect((await store.load()).requests, 0);
    });
  });

  test('AiCostGuard.recordResponse 累计请求与 token', () {
    final guard = AiCostGuard();
    guard.recordResponse(const AiUsage(promptTokens: 10, completionTokens: 5, totalTokens: 15));
    guard.recordResponse(null);
    expect(guard.requests, 2);
    expect(guard.promptTokens, 10);
    expect(guard.completionTokens, 5);
    expect(guard.totalTokens, 15);
  });

  test('OpenAiCompatibleClient 解析 usage；缺失 usage 时为 null', () async {
    var withUsage = true;
    final mock = MockClient((request) async {
      final body = <String, dynamic>{
        'choices': [
          {
            'message': {'content': '{"reply":"ok","actions":[]}'}
          }
        ],
      };
      if (withUsage) {
        body['usage'] = {'prompt_tokens': 11, 'completion_tokens': 7, 'total_tokens': 18};
      }
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final client = OpenAiCompatibleClient(baseUrl: 'https://example.test', apiKey: 'k', model: 'm', httpClient: mock);
    final r1 = await client.complete(messages: const [AiChatMessage(role: 'user', content: 'hi')]);
    expect(r1.usage, isNotNull);
    expect(r1.usage!.promptTokens, 11);
    expect(r1.usage!.completionTokens, 7);
    expect(r1.usage!.totalTokens, 18);

    withUsage = false;
    final r2 = await client.complete(messages: const [AiChatMessage(role: 'user', content: 'hi')]);
    expect(r2.usage, isNull);
  });

  group('AiChatService 用量记录', () {
    late AppDatabase db;
    late FakeClock clock;
    late LedgerRepository ledger;
    late TodoRepository todo;
    late JournalRepository journal;
    late AiToolExecutor executor;
    late AiConfigStore store;
    late AiUsageStore usageStore;
    late _UsageClient client;
    late AiChatService service;
    late AiCostGuard guard;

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
      usageStore = AiUsageStore(MemoryKeyValueStore());
      client = _UsageClient();
      guard = AiCostGuard(now: () => clock.now());
      service = AiChatService(
        executor: executor,
        store: store,
        usageStore: usageStore,
        costGuard: guard,
        clientFactory: (c, k) => client,
      );
    });

    tearDown(() async => db.close());

    test('成功响应记录 usage 与请求数；缓存命中不重复计', () async {
      await service.send('第一个问题');
      var t = await usageStore.load();
      expect([t.requests, t.promptTokens, t.completionTokens, t.totalTokens], [1, 20, 10, 30]);

      await service.send('第二个问题');
      t = await usageStore.load();
      expect([t.requests, t.totalTokens], [2, 60]);
      expect(client.calls, 2);
      expect(guard.requests, 2);
      expect(guard.totalTokens, 60);

      // 相同输入命中 60s 缓存：不再调用模型，不再计 usage
      await service.send('第二个问题');
      t = await usageStore.load();
      expect([t.requests, t.totalTokens], [2, 60]);
      expect(client.calls, 2);
    });
  });
}
