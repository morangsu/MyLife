import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';
import 'package:my_life/features/sync/data/auto_sync_coordinator.dart';
import 'package:my_life/features/sync/data/background_sync.dart';

class _DavServer {
  final Map<String, Uint8List> files = {};
  MockClient client() => MockClient((req) async {
        final key = Uri.decodeComponent(req.url.path);
        if (req.method == 'MKCOL') return http.Response('', 201);
        if (req.method == 'PUT') {
          files[key] = Uint8List.fromList(req.bodyBytes);
          return http.Response('', 201);
        }
        if (req.method == 'GET') {
          final b = files[key];
          return b == null ? http.Response('', 404) : http.Response.bytes(b, 200);
        }
        return http.Response('', 405);
      });
}

Future<MemoryKeyValueStore> _configuredStore({bool enabled = true}) async {
  final kv = MemoryKeyValueStore();
  final store = CloudSyncStore(kv);
  await store.saveConfig(CloudSyncConfig(
    enabled: enabled,
    provider: 'webdav',
    webdavUrl: 'https://dav.test/root',
    webdavPath: 'mylife/latest.backup',
    webdavUsername: 'u',
  ));
  await store.writeSecret(CloudSyncStore.webdavPasswordKey, 'p');
  return kv;
}

void main() {
  test('后台同步：云同步+自动同步开启时执行增量，关闭时跳过', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final db = AppDatabase.memory();
    final kv = await _configuredStore();
    final r = await runBackgroundCloudSync(db, clock, keyValueStore: kv, clientFactory: () => server.client());
    expect(r, isNotNull);
    expect(r!.bootstrapped, isTrue);
    expect(server.files.keys, contains('/root/mylife/latest.backup.d/manifest.bin'));

    await AppSettingsService(db, clock).setBool(AutoSyncCoordinator.autoEnabledKey, false);
    final r2 = await runBackgroundCloudSync(db, clock, keyValueStore: kv, clientFactory: () => server.client());
    expect(r2, isNull);
    await db.close();
  });

  test('后台同步：云同步总开关关闭时不执行', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final db = AppDatabase.memory();
    final kv = await _configuredStore(enabled: false);
    final r = await runBackgroundCloudSync(db, clock, keyValueStore: kv, clientFactory: () => server.client());
    expect(r, isNull);
    expect(server.files, isEmpty);
    await db.close();
  });

  test('后台同步：成功/失败写入本机诊断摘要，成功不清除上次成功时间', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final db = AppDatabase.memory();
    final kv = await _configuredStore();
    final ok = await runBackgroundCloudSync(db, clock, keyValueStore: kv, clientFactory: () => server.client());
    expect(ok, isNotNull);
    final diag = BackgroundSyncDiagnostics(db, clock);
    final first = await diag.load();
    expect(first.lastAttemptAt, isNotNull);
    expect(first.lastSuccessAt, isNotNull);
    expect(first.lastError, isNull);

    final badClient = MockClient((req) async => throw http.ClientException('offline'));
    await expectLater(
      runBackgroundCloudSync(db, clock, keyValueStore: kv, clientFactory: () => badClient),
      throwsA(anything),
    );
    final failed = await diag.load();
    expect(failed.lastAttemptAt, isNotNull);
    expect(failed.lastSuccessAt, isNotNull);
    expect(failed.lastError, contains('offline'));
    await diag.clear();
    expect((await diag.load()).isEmpty, isTrue);
    await db.close();
  });
}