import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/features/ai_assist/data/ai_client.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/ai_assist/domain/ai_chat_models.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';

void main() {
  test('AI 客户端拒绝非回环 HTTP Base URL', () async {
    var called = false;
    final client = OpenAiCompatibleClient(
      baseUrl: 'http://api.example.com',
      apiKey: 'test-key',
      model: 'm',
      httpClient: MockClient((req) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      client.complete(messages: const [AiChatMessage(role: 'user', content: 'hi')]),
      throwsA(isA<AiClientException>().having((e) => e.message, 'message', contains('HTTPS'))),
    );
    expect(called, isFalse);
  });

  test('AI 客户端区分鉴权/限流/服务端错误与超时', () async {
    Future<String> errorOf(int status) async {
      final client = OpenAiCompatibleClient(
        baseUrl: 'https://api.example.com',
        apiKey: 'test-key',
        model: 'm',
        httpClient: MockClient((req) async => http.Response('{}', status)),
      );
      try {
        await client.complete(messages: const [AiChatMessage(role: 'user', content: 'hi')]);
        return 'no-error';
      } on AiClientException catch (e) {
        return e.message;
      }
    }

    expect(await errorOf(401), contains('鉴权失败'));
    expect(await errorOf(403), contains('鉴权失败'));
    expect(await errorOf(429), contains('请求过于频繁'));
    expect(await errorOf(500), contains('AI 服务暂时不可用'));
    expect(await errorOf(404), contains('请求失败'));

    final slow = OpenAiCompatibleClient(
      baseUrl: 'https://api.example.com',
      apiKey: 'test-key',
      model: 'm',
      timeout: const Duration(milliseconds: 30),
      httpClient: MockClient((req) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('{}', 200);
      }),
    );
    await expectLater(
      slow.complete(messages: const [AiChatMessage(role: 'user', content: 'hi')]),
      throwsA(isA<AiClientException>().having((e) => e.message, 'message', contains('超时'))),
    );
  });

  test('云同步拒绝非回环 HTTP WebDAV 地址', () async {
    final db = AppDatabase.memory();
    final clock = FakeClock(DateTime(2026, 12, 20, 12));
    final store = CloudSyncStore(MemoryKeyValueStore());
    await store.saveConfig(const CloudSyncConfig(
      enabled: true,
      provider: 'webdav',
      webdavUrl: 'http://dav.example.com',
      webdavPath: 'mylife/latest.backup',
      webdavUsername: 'u',
    ));
    await store.writeSecret(CloudSyncStore.webdavPasswordKey, 'p');
    final svc = CloudSyncService(
      store: store,
      backup: BackupService(db, clock),
      clientFactory: () => MockClient((req) async => http.Response('', 500)),
    );
    await expectLater(
      svc.upload(),
      throwsA(isA<CloudSyncException>().having((e) => e.message, 'message', contains('HTTPS'))),
    );
    await db.close();
  });
}
