import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/tags/tag_service.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/journal/data/journal_repository.dart';
import 'package:my_life/features/ledger/data/ledger_repository.dart';
import 'package:my_life/features/settings/data/backup_crypto.dart';
import 'package:my_life/features/settings/data/backup_service.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';
import 'package:my_life/features/settings/data/sync_key_codec.dart';

void main() {
  late FakeClock clock;
  setUp(() => clock = FakeClock(DateTime(2026, 12, 18, 12)));

  Future<AppDatabase> seededDb(String note) async {
    final db = AppDatabase.memory();
    final tags = TagService(db);
    final ledger = LedgerRepository(db, clock, tags);
    await ledger.createTransaction(kind: 'expense', amountCents: 3000, occurredAt: clock.now(), note: note);
    await JournalRepository(db, clock, tags).saveForDate(date: '2026-12-18', content: '日记-$note');
    return db;
  }

  Map<String, dynamic> headerOf(Uint8List bytes) {
    final nl = bytes.indexOf(0x0A);
    return jsonDecode(utf8.decode(bytes.sublist(0, nl))) as Map<String, dynamic>;
  }

  test('配置与密钥分离：普通配置不含密钥/令牌；同步密钥生成/轮换/导入校验', () async {
    final kv = MemoryKeyValueStore();
    final store = CloudSyncStore(kv);
    await store.saveConfig(const CloudSyncConfig(enabled: false, provider: 'github', githubRepo: 'o/r'));
    expect(kv.data[CloudSyncStore.configKey]!, isNot(contains('token')));
    await store.writeSecret(CloudSyncStore.githubTokenKey, 'ghp_secret');
    expect(kv.data[CloudSyncStore.configKey]!, isNot(contains('ghp_secret')));
    final db = await seededDb('x');
    final svc = CloudSyncService(store: store, backup: BackupService(db, clock), clientFactory: () => MockClient((r) async => http.Response('', 500)));
    await expectLater(svc.upload(), throwsA(isA<CloudSyncException>())); // 未开启
    await expectLater(svc.readSyncKeyBytes(), throwsA(isA<CloudSyncException>()));
    await expectLater(svc.importSyncKey('not-a-key'), throwsA(isA<CloudSyncException>()));
    final k1 = await svc.ensureSyncKey();
    expect(SyncKeyCodec.tryDecode(k1), k1);
    expect(await svc.ensureSyncKey(), k1);
    expect(kv.data[CloudSyncStore.syncKeyKey], k1);
    expect(kv.data[CloudSyncStore.configKey]!, isNot(contains(k1)));
    final k2 = await svc.rotateSyncKey();
    expect(k2, isNot(k1));
    expect(await svc.syncKeyText(), k2);
    final imported = SyncKeyCodec.generate();
    expect(await svc.importSyncKey('  ${SyncKeyCodec.display(imported).replaceAll('\n', ' ')} '), imported);
    expect(await svc.syncKeyText(), imported);
    await svc.saveConfig(const CloudSyncConfig(enabled: true, provider: 'github', githubRepo: 'o/r'));
    await expectLater(svc.upload(), throwsA(isA<CloudSyncException>())); // 缺 token
    await db.close();
  });

  test('WebDAV：同步密钥 v3 加密上传（非明文）→ 合并/覆盖恢复；错误密钥拒绝', () async {
    final remote = <String, Uint8List>{};
    String? lastAuth;
    final mock = MockClient((req) async {
      expect(req.headers['Authorization'], isNotNull);
      lastAuth = req.headers['Authorization'];
      if (req.method == 'PUT') {
        remote[req.url.path] = Uint8List.fromList(req.bodyBytes);
        return http.Response('', 201);
      }
      final data = remote[req.url.path];
      if (data == null) return http.Response('not found', 404);
      return http.Response.bytes(data, 200);
    });
    final source = await seededDb('机密午饭');
    final kv1 = MemoryKeyValueStore();
    final store1 = CloudSyncStore(kv1);
    await store1.saveConfig(const CloudSyncConfig(enabled: true, provider: 'webdav', webdavUrl: 'https://dav.example.test/dav', webdavUsername: 'alice', webdavPath: 'mylife/latest.backup'));
    await store1.writeSecret(CloudSyncStore.webdavPasswordKey, 'pass123');
    final uploader = CloudSyncService(store: store1, backup: BackupService(source, clock), clientFactory: () => mock);
    final n = await uploader.upload();
    expect(n, greaterThan(100));
    final keyText = (await uploader.syncKeyText())!;
    expect(SyncKeyCodec.tryDecode(keyText), keyText);
    expect(lastAuth, 'Basic ${base64Encode(utf8.encode('alice:pass123'))}');
    final bytes = remote['/dav/mylife/latest.backup']!;
    expect(BackupCrypto.isEncryptedContainer(bytes), isTrue);
    final h = headerOf(bytes);
    expect(h['version'], BackupCrypto.keyVersion);
    expect(h['kdf'], 'hkdf-sha256');
    expect(utf8.decode(bytes.sublist(0, bytes.length < 400 ? bytes.length : 400), allowMalformed: true), isNot(contains('机密午饭')));
    expect(kv1.data[CloudSyncStore.configKey]!, isNot(contains('pass123')));
    expect(kv1.data[CloudSyncStore.configKey]!, isNot(contains(keyText)));

    // 合并恢复
    final target = AppDatabase.memory();
    await LedgerRepository(target, clock, TagService(target)).createTransaction(kind: 'expense', amountCents: 100, occurredAt: clock.now(), note: '本机已有');
    final store2 = CloudSyncStore(MemoryKeyValueStore());
    await store2.saveConfig(await store1.loadConfig());
    await store2.writeSecret(CloudSyncStore.webdavPasswordKey, 'pass123');
    await store2.writeSyncKey(keyText);
    final downloader = CloudSyncService(store: store2, backup: BackupService(target, clock), clientFactory: () => mock);
    final report = await downloader.restoreFromCloud(merge: true);
    expect(report, contains('合并完成'));
    final notes = (await target.select(target.transactions).get()).map((t) => t.note).toList();
    expect(notes, containsAll(['本机已有', '机密午饭']));
    expect((await target.select(target.journals).get()).single.content, '日记-机密午饭');

    // 错误同步密钥拒绝且不改数据
    final storeWrong = CloudSyncStore(MemoryKeyValueStore());
    await storeWrong.saveConfig(await store1.loadConfig());
    await storeWrong.writeSecret(CloudSyncStore.webdavPasswordKey, 'pass123');
    await storeWrong.writeSyncKey(SyncKeyCodec.generate());
    final wrong = CloudSyncService(store: storeWrong, backup: BackupService(target, clock), clientFactory: () => mock);
    await expectLater(wrong.restoreFromCloud(merge: false), throwsA(isA<FormatException>()));
    expect((await target.select(target.transactions).get()).map((t) => t.note), containsAll(['本机已有', '机密午饭']));

    // 覆盖恢复
    final report2 = await downloader.restoreFromCloud(merge: false);
    expect(report2, contains('恢复完成'));
    final notes2 = (await target.select(target.transactions).get()).map((t) => t.note).toList();
    expect(notes2, ['机密午饭']);
    await source.close();
    await target.close();
  });

  test('旧版口令备份：restoreFromCloud 无密钥拒绝；legacyPassphrase 可解密 v2 容器；错误口令拒绝', () async {
    final source = await seededDb('legacy 数据');
    final legacyBytes = await BackupService(source, clock).exportEncryptedBytes('legacy-pass-1234');
    expect(headerOf(legacyBytes)['version'], BackupCrypto.containerVersion);
    final mock = MockClient((req) async => http.Response.bytes(legacyBytes, 200));
    final target = AppDatabase.memory();
    final store = CloudSyncStore(MemoryKeyValueStore());
    await store.saveConfig(const CloudSyncConfig(enabled: true, provider: 'webdav', webdavUrl: 'https://dav.example.test/dav', webdavUsername: 'u', webdavPath: 'mylife/latest.backup'));
    await store.writeSecret(CloudSyncStore.webdavPasswordKey, 'pw');
    final svc = CloudSyncService(store: store, backup: BackupService(target, clock), clientFactory: () => mock);
    await expectLater(svc.restoreFromCloud(merge: false), throwsA(isA<CloudSyncException>()));
    await expectLater(svc.restoreFromCloud(merge: false, legacyPassphrase: 'wrong-pass-1234'), throwsA(isA<FormatException>()));
    final rep = await svc.restoreFromCloud(merge: false, legacyPassphrase: 'legacy-pass-1234');
    expect(rep, contains('恢复完成'));
    expect((await target.select(target.transactions).get()).single.note, 'legacy 数据');
    await source.close();
    await target.close();
  });

  test('GitHub：同步密钥 v3 上传（首次创建无 sha → 次带 sha）→ 下载还原；Bearer 鉴权', () async {
    Uint8List? stored;
    var sha = '';
    final requests = <String>[];
    final mock = MockClient((req) async {
      requests.add('${req.method} ${req.url.path}');
      expect(req.headers['Authorization'], 'Bearer ghp_tok');
      if (req.method == 'GET') {
        if (stored == null) return http.Response('{}', 404);
        return http.Response(jsonEncode({'sha': sha, 'content': base64Encode(stored!), 'encoding': 'base64'}), 200);
      }
      if (req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        stored = base64Decode(body['content'] as String);
        final putCount = requests.where((r) => r.startsWith('PUT')).length;
        if (putCount == 1) {
          expect(body.containsKey('sha'), isFalse);
        } else {
          expect(body['sha'], isNotNull);
        }
        sha = 'sha-$putCount';
        return http.Response(jsonEncode({'content': {'sha': sha}}), 201);
      }
      return http.Response('', 405);
    });
    final db = await seededDb('github 数据');
    final store = CloudSyncStore(MemoryKeyValueStore());
    await store.saveConfig(const CloudSyncConfig(enabled: true, provider: 'github', githubRepo: 'owner/repo', githubBranch: 'main', githubPath: 'mylife/latest.backup'));
    await store.writeSecret(CloudSyncStore.githubTokenKey, 'ghp_tok');
    await store.writeSecret(CloudSyncStore.syncKeyKey, SyncKeyCodec.generate());
    final svc = CloudSyncService(store: store, backup: BackupService(db, clock), clientFactory: () => mock);
    await svc.upload();
    expect(requests.any((r) => r.contains('/repos/owner/repo/contents/mylife/latest.backup')), isTrue);
    expect(headerOf(stored!)['version'], BackupCrypto.keyVersion);
    await svc.upload();
    expect(requests.where((r) => r.startsWith('GET')).length, 2);
    expect(requests.where((r) => r.startsWith('PUT')).length, 2);
    final target = AppDatabase.memory();
    final svc2 = CloudSyncService(store: store, backup: BackupService(target, clock), clientFactory: () => mock);
    final rep = await svc2.restoreFromCloud(merge: false);
    expect(rep, contains('恢复完成'));
    expect((await target.select(target.transactions).get()).single.note, 'github 数据');
    await db.close();
    await target.close();
  });

  test('Gitee：同步密钥 v3 首次 POST 创建 → 再次 PUT 带 sha → 下载还原；令牌在 Authorization 头', () async {
    Uint8List? stored;
    var sha = '';
    final methods = <String>[];
    final mock = MockClient((req) async {
      methods.add(req.method);
      expect(req.headers['Authorization'] ?? req.headers['authorization'], 'token gitee_tok');
      expect(req.url.queryParameters.containsKey('access_token'), isFalse);
      if (req.method == 'GET') {
        if (stored == null) return http.Response('{}', 404);
        return http.Response(jsonEncode({'sha': sha, 'content': base64Encode(stored!)}), 200);
      }
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body.containsKey('access_token'), isFalse);
      expect(body['branch'], 'master');
      stored = base64Decode(body['content'] as String);
      if (req.method == 'POST') {
        expect(body.containsKey('sha'), isFalse);
      } else if (req.method == 'PUT') {
        expect(body['sha'], isNotNull);
      }
      sha = 'gsha';
      return http.Response(jsonEncode({'sha': sha}), req.method == 'POST' ? 201 : 200);
    });
    final db = await seededDb('gitee 数据');
    final store = CloudSyncStore(MemoryKeyValueStore());
    await store.saveConfig(const CloudSyncConfig(enabled: true, provider: 'gitee', giteeRepo: 'me/repo', giteeBranch: 'master', giteePath: 'mylife/latest.backup'));
    await store.writeSecret(CloudSyncStore.giteeTokenKey, 'gitee_tok');
    await store.writeSecret(CloudSyncStore.syncKeyKey, SyncKeyCodec.generate());
    final svc = CloudSyncService(store: store, backup: BackupService(db, clock), clientFactory: () => mock);
    await svc.upload();
    expect(methods, ['GET', 'POST']);
    await svc.upload();
    expect(methods, ['GET', 'POST', 'GET', 'PUT']);
    expect(BackupCrypto.isEncryptedContainer(stored!), isTrue);
    expect(headerOf(stored!)['kdf'], 'hkdf-sha256');
    final target = AppDatabase.memory();
    final svc2 = CloudSyncService(store: store, backup: BackupService(target, clock), clientFactory: () => mock);
    final rep = await svc2.restoreFromCloud(merge: false);
    expect(rep, contains('恢复完成'));
    expect((await target.select(target.transactions).get()).single.note, 'gitee 数据');
    await db.close();
    await target.close();
  });
}
