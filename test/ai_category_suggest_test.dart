import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/data/category_suggester.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _FakeClient implements AiClient {
  final AiModelResponse response;
  _FakeClient(this.response);
  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async => response;
}

AiModelResponse _resp(String reply, List<AiToolCall> actions) => AiModelResponse(reply: reply, actions: actions);

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late LedgerRepository ledger;
  late CategorySuggester suggester;

  setUp(() async {
    db = AppDatabase.memory();
    clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(db);
    ledger = LedgerRepository(db, clock, tags);
    suggester = CategorySuggester(db);
    final food = await ledger.addCategory('餐饮');
    final transport = await ledger.addCategory('交通');
    await ledger.addCategory('购物');
    await ledger.createTransaction(kind: 'expense', amountCents: 3000, categoryId: food, occurredAt: clock.now(), note: '午饭 面馆');
    await ledger.createTransaction(kind: 'expense', amountCents: 3500, categoryId: food, occurredAt: clock.now(), note: '午饭 外卖');
    await ledger.createTransaction(kind: 'expense', amountCents: 500, categoryId: transport, occurredAt: clock.now(), note: '地铁');
  });
  tearDown(() async => db.close());

  test('CategorySuggester：分类名匹配 > 历史相似备注 > 常用分类；无分类返回 null', () async {
    final byName = await suggester.suggest(note: '餐饮');
    expect(byName?.name, '餐饮');
    expect(byName?.reason, '分类名称匹配');
    expect(byName?.score, 1.0);
    final lunch = await suggester.suggest(note: '午饭 牛肉面');
    expect(lunch?.name, '餐饮');
    expect(lunch?.reason, '历史相似备注');
    expect(lunch!.score, greaterThan(0.3));
    final metro = await suggester.suggest(note: '地铁充值');
    expect(metro?.name, '交通');
    expect(metro?.reason, '历史相似备注');
    final fallback = await suggester.suggest(note: 'xyzqwe');
    expect(fallback?.name, '餐饮');
    expect(fallback?.reason, '常用分类');
    final emptyDb = AppDatabase.memory();
    expect(await CategorySuggester(emptyDb).suggest(note: '午饭'), isNull);
    await emptyDb.close();
  });

  Future<AiChatService> buildService(AiModelResponse response, {bool confirmWrites = false}) async {
    final tags = TagService(db);
    final todo = TodoRepository(db, clock, tags);
    final journal = JournalRepository(db, clock, tags);
    final executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: todo, journal: journal);
    final kv = MemoryKeyValueStore();
    final store = AiConfigStore(kv);
    await store.saveApiKey('sk-test');
    await store.saveConfig(AiConfig(enabled: true, baseUrl: 'https://example.test', model: 'mock', journalReadable: true, confirmWrites: confirmWrites));
    return AiChatService(
      executor: executor,
      store: store,
      clientFactory: (c, k) => _FakeClient(response),
      categorySuggester: suggester,
    );
  }

  test('AI createTransaction 未给分类：只追加分类建议，不自动写入分类；正常审计', () async {
    final svc = await buildService(_resp('好的，已记午饭', [
      const AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 3200, 'local_date': '2026-12-18', 'note': '午饭 牛肉面'}),
    ]));
    final reply = await svc.send('午饭 32 元');
    expect(reply.actions, hasLength(1));
    expect(reply.actions.single.ok, isTrue);
    expect(reply.actions.single.message, contains('已执行 createTransaction'));
    expect(reply.actions.single.message, contains('分类建议：餐饮'));
    final txn = (await ledger.getById(reply.actions.single.entityId!))!;
    expect(txn.note, '午饭 牛肉面');
    expect(txn.categoryId, isNull);
    final audits = await db.select(db.aiAuditLogs).get();
    expect(audits.where((a) => a.actor == 'ai').length, 1);
    expect(audits.last.actor, 'ai');
  });

  test('AI 二次确认开启：reply 带分类建议且先不落库；确认后执行仍不自动写分类', () async {
    final svc = await buildService(_resp('好的，已记地铁', [
      const AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 500, 'local_date': '2026-12-18', 'note': '地铁 通勤'}),
    ]), confirmWrites: true);
    final reply = await svc.send('地铁 5 元');
    expect(reply.actions, isEmpty);
    expect(reply.pendingActions, hasLength(1));
    expect(reply.reply, contains('分类建议：交通'));
    expect(reply.reply, contains('未自动写入'));
    expect(await db.select(db.transactions).get(), hasLength(3));
    final outcomes = await svc.executeActions(reply.pendingActions);
    expect(outcomes.single.ok, isTrue);
    expect(outcomes.single.message, contains('分类建议：交通'));
    final txns = await db.select(db.transactions).get();
    expect(txns, hasLength(4));
    expect(txns.last.categoryId, isNull);
  });

  test('suggestCategory 只读动作：返回建议且不写流水/不写审计', () async {
    final svc = await buildService(_resp('', const []));
    final before = (await db.select(db.transactions).get()).length;
    final beforeAudit = (await db.select(db.aiAuditLogs).get()).length;
    final outcomes = await svc.executeActions([
      const AiToolCall(tool: 'suggestCategory', args: {'note': '午饭 牛肉面', 'kind': 'expense'}),
    ]);
    expect(outcomes.single.ok, isTrue);
    expect(outcomes.single.message, contains('分类建议：餐饮'));
    expect((await db.select(db.transactions).get()).length, before);
    expect((await db.select(db.aiAuditLogs).get()).length, beforeAudit);
  });
}
