import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_history.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/ai_assist/domain/ai_cost.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _StreamingClient implements StreamingAiClient {
  _StreamingClient(this.content, {this.usage});
  final String content;
  final AiUsage? usage;

  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    throw UnimplementedError();
  }

  @override
  Stream<AiStreamDelta> stream({required List<AiChatMessage> messages, AiCancelToken? cancelToken}) async* {
    final mid = content.length ~/ 2;
    yield AiStreamDelta(content: content.substring(0, mid));
    yield AiStreamDelta(content: content.substring(mid));
    if (usage != null) yield AiStreamDelta(usage: usage);
  }
}

class _SlowStreamClient implements StreamingAiClient {
  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async {
    throw UnimplementedError();
  }

  @override
  Stream<AiStreamDelta> stream({required List<AiChatMessage> messages, AiCancelToken? cancelToken}) async* {
    yield const AiStreamDelta(content: '{"reply":"部分');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (cancelToken?.isCancelled == true) throw const AiCancelledException();
    yield const AiStreamDelta(content: '","actions":[]}');
  }
}

void main() {
  test('extractPartialReplyText：未闭合字符串、转义与纯文本前缀', () {
    expect(extractPartialReplyText('{"reply":"你'), '你');
    expect(extractPartialReplyText('{"reply":"你好","actions":[]}'), '你好');
    final escapedNewline = '{"reply":"a' + String.fromCharCode(0x5c) + 'nb"}';
    expect(extractPartialReplyText(escapedNewline), 'a' + String.fromCharCode(0x0a) + 'b');
    expect(extractPartialReplyText('plain text'), 'plain text');
    expect(extractPartialReplyText('{"actions":[]}'), isNull);
  });

  test('OpenAiCompatibleClient.stream 解析 SSE 内容与 usage，并携带 stream=true', () async {
    final content = '{"reply":"你好","actions":[]}';
    final first = content.substring(0, 10);
    final second = content.substring(10);
    final nl = String.fromCharCode(10);
    final body = 'data: ' + jsonEncode({'choices': [{'delta': {'content': first}}]}) + nl + nl +
        'data: ' + jsonEncode({'choices': [{'delta': {'content': second}}]}) + nl + nl +
        'data: ' + jsonEncode({'choices': [], 'usage': {'prompt_tokens': 3, 'completion_tokens': 2, 'total_tokens': 5}}) + nl + nl +
        'data: [DONE]' + nl + nl;
    final mock = MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer test-key');
      final b = jsonDecode(req.body) as Map<String, dynamic>;
      expect(b['stream'], isTrue);
      expect(b['stream_options'], {'include_usage': true});
      return http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'text/event-stream; charset=utf-8'});
    });
    final client = OpenAiCompatibleClient(baseUrl: 'https://api.example.com', apiKey: 'test-key', model: 'm', httpClient: mock);
    final deltas = await client.stream(messages: const [AiChatMessage(role: 'user', content: 'hi')]).toList();
    expect(deltas.where((d) => d.content != null).map((d) => d.content!).join(), content);
    expect(deltas.last.usage?.totalTokens, 5);
  });

  test('OpenAiCompatibleClient.stream 可被取消令牌中止', () async {
    final nl = String.fromCharCode(10);
    final body = 'data: ' + jsonEncode({'choices': [{'delta': {'content': '{"reply":"你'}}]}) + nl + nl +
        'data: ' + jsonEncode({'choices': [{'delta': {'content': '好","actions":[]}'}}]}) + nl + nl +
        'data: [DONE]' + nl + nl;
    final mock = MockClient((req) async => http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'text/event-stream; charset=utf-8'}));
    final client = OpenAiCompatibleClient(baseUrl: 'https://api.example.com', apiKey: 'test-key', model: 'm', httpClient: mock);
    final token = AiCancelToken();
    final seen = <AiStreamDelta>[];
    await expectLater(
      client.stream(messages: const [AiChatMessage(role: 'user', content: 'hi')], cancelToken: token).map((d) {
        seen.add(d);
        token.cancel();
        return d;
      }).drain<void>(),
      throwsA(isA<AiCancelledException>()),
    );
    expect(seen, isNotEmpty);
  });

  group('AiChatService.sendStream', () {
    late AppDatabase db;
    late FakeClock clock;
    late TagService tags;
    late LedgerRepository ledger;
    late TodoRepository todo;
    late JournalRepository journal;
    late AiToolExecutor executor;
    late AiConfigStore store;

    setUp(() async {
      db = AppDatabase.memory();
      clock = FakeClock(DateTime(2026, 12, 18, 12));
      tags = TagService(db);
      ledger = LedgerRepository(db, clock, tags);
      todo = TodoRepository(db, clock, tags);
      journal = JournalRepository(db, clock, tags);
      executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: todo, journal: journal);
      store = AiConfigStore(MemoryKeyValueStore());
      await store.saveApiKey('sk-test');
    });

    tearDown(() async => db.close());

    test('流式回复拼接、工具执行与 usage 返回', () async {
      final content = '{"reply":"好的，已记录","actions":[{"tool":"createTransaction","args":{"kind":"expense","amount_cents":3000,"note":"午饭","local_date":"2026-12-18"}}]}';
      final service = AiChatService(
        executor: executor,
        store: store,
        clientFactory: (c, k) => _StreamingClient(content, usage: const AiUsage(promptTokens: 10, completionTokens: 5, totalTokens: 15)),
      );
      final events = await service.sendStream('午饭 30').toList();
      final deltas = events.whereType<AiChatStreamDelta>().map((e) => e.text).join();
      expect(deltas, '好的，已记录');
      final done = events.whereType<AiChatStreamDone>().single;
      expect(done.reply.reply, '好的，已记录');
      expect(done.reply.actions, hasLength(1));
      expect(done.reply.actions.first.ok, isTrue);
      expect(done.reply.actions.first.auditId, isNotNull);
      expect(done.reply.usage?.totalTokens, 15);
      expect((await db.select(db.transactions).get()).single.amountCents, 3000);
    });

    test('取消流式请求：返回取消事件、不执行工具、写作废', () async {
      final service = AiChatService(
        executor: executor,
        store: store,
        clientFactory: (c, k) => _SlowStreamClient(),
      );
      final token = AiCancelToken();
      final events = <AiChatStreamEvent>[];
      await for (final ev in service.sendStream('取消测试', cancelToken: token)) {
        events.add(ev);
        if (ev is AiChatStreamDelta) token.cancel();
      }
      final cancelled = events.whereType<AiChatStreamCancelled>();
      expect(cancelled, isNotEmpty);
      expect(cancelled.first.partialText, contains('部分'));
      expect(events.whereType<AiChatStreamDone>(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
    });
  });

  test('AI 费用估算与单价配置持久化', () async {
    final store = AiConfigStore(MemoryKeyValueStore());
    final defaults = await store.loadConfig();
    expect(defaults.inputPricePerMillion, 2.0);
    expect(defaults.outputPricePerMillion, 3.0);
    await store.saveConfig(const AiConfig(inputPricePerMillion: 1.5, outputPricePerMillion: 4.5));
    final loaded = await store.loadConfig();
    expect(loaded.inputPricePerMillion, 1.5);
    expect(loaded.outputPricePerMillion, 4.5);
    final cost = estimateAiCostYuan(
      promptTokens: 1000000,
      completionTokens: 500000,
      inputPricePerMillion: 1.5,
      outputPricePerMillion: 4.5,
    );
    expect(cost, closeTo(3.75, 1e-9));
    expect(formatAiCostYuan(3.75), '¥3.7500');
    expect(formatAiCostYuan(0), '¥0.0000');
  });

  test('AI 对话历史持久化：工具动作、撤销状态、待确认动作与用量', () async {
    final store = AiChatHistoryStore(MemoryKeyValueStore());
    await store.save(const [
      AiChatHistoryEntry(
        fromUser: false,
        text: '已执行',
        actions: [
          AiActionOutcome(tool: 'createTransaction', ok: true, message: '已执行 createTransaction', auditId: 7, entityType: 'transaction', entityId: 3),
        ],
        usage: AiUsage(promptTokens: 10, completionTokens: 5, totalTokens: 15),
      ),
      AiChatHistoryEntry(
        fromUser: false,
        text: '待确认',
        pending: [AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 3000})],
        fallback: true,
      ),
      AiChatHistoryEntry(
        fromUser: false,
        text: '已撤销',
        actions: [AiActionOutcome(tool: 'createTransaction', ok: true, message: '已执行 createTransaction', auditId: 8, undone: true)],
      ),
    ]);
    final loaded = await store.load();
    expect(loaded, hasLength(3));
    expect(loaded[0].actions.single.auditId, 7);
    expect(loaded[0].actions.single.undone, isFalse);
    expect(loaded[0].usage?.totalTokens, 15);
    expect(loaded[1].pending.single.tool, 'createTransaction');
    expect(loaded[1].pending.single.args['amount_cents'], 3000);
    expect(loaded[1].fallback, isTrue);
    expect(loaded[2].actions.single.undone, isTrue);
  });
}
