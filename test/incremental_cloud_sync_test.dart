import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';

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

Future<CloudSyncService> _service(AppDatabase db, FakeClock clock, _DavServer server, {String? keyText}) async {
  final store = CloudSyncStore(MemoryKeyValueStore());
  await store.saveConfig(const CloudSyncConfig(
    enabled: true,
    provider: 'webdav',
    webdavUrl: 'https://dav.test/root',
    webdavPath: 'mylife/latest.backup',
    webdavUsername: 'u',
  ));
  final svc = CloudSyncService(store: store, backup: BackupService(db, clock), clientFactory: () => server.client());
  await svc.saveSecrets(webdavPassword: 'p');
  if (keyText != null) {
    await svc.importSyncKey(keyText);
  } else {
    await svc.ensureSyncKey();
  }
  return svc;
}

void main() {
  test('CloudSyncService 增量：首次建立基线、第二设备接入、增量同步', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final dbA = AppDatabase.memory();
    final dbB = AppDatabase.memory();
    final tagsA = TagService(dbA);
    await JournalRepository(dbA, clock, tagsA).saveForDate(date: '2026-12-19', content: '来自A');
    final svcA = await _service(dbA, clock, server);
    final keyText = (await svcA.syncKeyText())!;
    final r1 = await svcA.syncIncremental();
    expect(r1.bootstrapped, isTrue);
    expect(server.files.keys, contains('/root/mylife/latest.backup.d/manifest.bin'));
    expect(server.files.keys, contains('/root/mylife/latest.backup.d/base-1.bin'));

    final svcB = await _service(dbB, clock, server, keyText: keyText);
    final r2 = await svcB.syncIncremental();
    expect(r2.bootstrapped, isFalse);
    expect((await dbB.select(dbB.journals).get()).single.content, '来自A');

    await dbA.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['A已修改']);
    final r3 = await svcA.syncIncremental();
    expect(r3.uploadedDelta, isTrue);
    final r4 = await svcB.syncIncremental();
    expect(r4.appliedOps, greaterThanOrEqualTo(1));
    expect((await dbB.select(dbB.journals).get()).single.content, 'A已修改');
    await dbA.close();
    await dbB.close();
  });

  test('CloudSyncService 手动恢复/上传：增量已初始化时用增量清单、上传重建新代次', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final dbA = AppDatabase.memory();
    final dbB = AppDatabase.memory();
    final tagsA = TagService(dbA);
    await JournalRepository(dbA, clock, tagsA).saveForDate(date: '2026-12-19', content: '远端一');
    final svcA = await _service(dbA, clock, server);
    final keyText = (await svcA.syncKeyText())!;
    await svcA.syncIncremental();
    final svcB = await _service(dbB, clock, server, keyText: keyText);
    await svcB.syncIncremental();

    // A 修改后 B 手动“合并恢复”走增量同步
    await dbA.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['远端二']);
    await svcA.syncIncremental();
    final mergeReport = await svcB.restoreFromCloud(merge: true);
    expect(mergeReport, contains('增量同步完成'));
    expect((await dbB.select(dbB.journals).get()).single.content, '远端二');

    // B 本地新增数据后“覆盖恢复”应被远端增量状态覆盖
    await dbB.customStatement("INSERT INTO journals (local_date, content, tags_json, source, ai_generated, created_at, updated_at) VALUES ('2026-12-18', '本地临增', '[]', 'manual', 0, 1, 1)");
    expect((await dbB.select(dbB.journals).get()).length, 2);
    final overwriteReport = await svcB.restoreFromCloud(merge: false);
    expect(overwriteReport, contains('增量覆盖恢复完成'));
    expect((await dbB.select(dbB.journals).get()).length, 1);
    expect((await dbB.select(dbB.journals).get()).single.content, '远端二');

    // A 手动上传：写旧全量 + 重建增量 baseline（generation 2），B 能拉取新代次
    await dbA.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['第三代']);
    await svcA.upload();
    expect(server.files.keys, contains('/root/mylife/latest.backup'));
    expect(server.files.keys, contains('/root/mylife/latest.backup.d/base-2.bin'));
    final rB = await svcB.syncIncremental();
    expect((await dbB.select(dbB.journals).get()).single.content, '第三代');
    expect(rB.bootstrapped, isFalse);
    await dbA.close();
    await dbB.close();
  });

  test('新设备未自动同步过，手动合并/覆盖恢复也能识别云端增量清单', () async {
    final server = _DavServer();
    final clock = FakeClock(DateTime(2026, 12, 19, 12));
    final dbA = AppDatabase.memory();
    await JournalRepository(dbA, clock, TagService(dbA)).saveForDate(date: '2026-12-19', content: 'v1');
    final svcA = await _service(dbA, clock, server);
    final keyText = (await svcA.syncKeyText())!;
    await svcA.syncIncremental();
    await dbA.customStatement('UPDATE journals SET content = ? WHERE id = 1', ['v2']);
    final rA = await svcA.syncIncremental();
    expect(rA.uploadedDelta, isTrue);

    final dbC = AppDatabase.memory();
    final svcC = await _service(dbC, clock, server, keyText: keyText);
    final mergeRep = await svcC.restoreFromCloud(merge: true);
    expect(mergeRep, contains('增量同步完成'));
    expect((await dbC.select(dbC.journals).get()).single.content, 'v2');

    final dbD = AppDatabase.memory();
    final svcD = await _service(dbD, clock, server, keyText: keyText);
    final overwriteRep = await svcD.restoreFromCloud(merge: false);
    expect(overwriteRep, contains('增量覆盖恢复完成'));
    expect((await dbD.select(dbD.journals).get()).single.content, 'v2');
    await dbA.close();
    await dbC.close();
    await dbD.close();
  });
}