import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_chat_service.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/data/ai_tool_executor.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/todo/data/todo_repository.dart';

class _Client implements AiClient {
  final AiModelResponse r;
  _Client(this.r);
  @override
  Future<AiModelResponse> complete({required List<AiChatMessage> messages}) async => r;
}

void main() {
  Future<(AppDatabase, AiChatService)> build(AiModelResponse response) async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 18, 12));
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    final executor = AiToolExecutor(db: db, clock: clock, tags: tags, ledger: ledger, todo: TodoRepository(db, clock, tags), journal: JournalRepository(db, clock, tags));
    final store = AiConfigStore(MemoryKeyValueStore());
    await store.saveApiKey('sk-test');
    final svc = AiChatService(executor: executor, store: store, clientFactory: (c, k) => _Client(response));
    return (db, svc);
  }

  test('AI createTransaction 接受 ISO 日期时间字符串 occurred_at（真实模型输出容错）', () async {
    final (db, svc) = await build(AiModelResponse(reply: 'ok', actions: const [
      AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 1200, 'occurred_at': '2026-12-18T09:30:00+08:00', 'note': 'iso'}),
    ]));
    final reply = await svc.send('iso 12');
    expect(reply.actions.single.ok, isTrue);
    final t = (await db.select(db.transactions).get()).single;
    expect(t.amountCents, 1200);
    expect(t.localDate, '2026-12-18');
    expect(t.note, 'iso');
    await db.close();
  });

  test('AI createTransaction 接受纯日期字符串 occurred_at；非法字符串拒绝且不落库', () async {
    final (db1, svc1) = await build(AiModelResponse(reply: 'ok', actions: const [
      AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 800, 'occurred_at': '2026-12-17', 'note': 'date'}),
    ]));
    final r1 = await svc1.send('date 8');
    expect(r1.actions.single.ok, isTrue);
    expect((await db1.select(db1.transactions).get()).single.localDate, '2026-12-17');
    await db1.close();
    final (db2, svc2) = await build(AiModelResponse(reply: 'ok', actions: const [
      AiToolCall(tool: 'createTransaction', args: {'kind': 'expense', 'amount_cents': 800, 'occurred_at': 'not-a-date', 'note': 'bad'}),
    ]));
    final r2 = await svc2.send('bad 8');
    expect(r2.actions.single.ok, isFalse);
    expect(r2.actions.single.message, contains('occurred_at 必须为'));
    expect(await db2.select(db2.transactions).get(), isEmpty);
    await db2.close();
  });
}
