import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/features/settings/data/db_encryption_service.dart';

void main() {
  late Directory dir;
  late String dbPath;
  late MemoryEncryptionKeyStore store;
  late DbEncryptionService svc;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mylife_enc_');
    dbPath = '${dir.path}/my_life.sqlite';
    store = MemoryEncryptionKeyStore();
    svc = DbEncryptionService(store, dbPathOverride: () async => dbPath);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> writeState(String s) async {
    await File('$dbPath.state').writeAsString(s, flush: true);
  }

  /// 走完整启用流程，返回密钥；结束时已关闭数据库。
  Future<String> setupEncrypted() async {
    final plain = AppDatabase.file(File(dbPath));
    await plain.customStatement("INSERT INTO categories (name) VALUES ('餐饮')");
    await svc.prepareEnable(plain);
    await plain.close();
    final key = (await svc.resolveKeyOnStartup())!;
    return key;
  }

  test('SQLCipher 引擎可用；初始为 plain 明文', () async {
    expect(await svc.state(), DbEncryptionService.statePlain);
    expect(await svc.isEncrypted(), isFalse);
    expect(await svc.isPending(), isFalse);
    expect(File('$dbPath.state').readAsStringSync(), DbEncryptionService.statePlain);
    expect(await store.read(DbEncryptionService.stateName), isNull);
    final db = AppDatabase.file(File(dbPath));
    final ver = await db.cipherVersion();
    expect(ver, isNotNull);
    expect(ver, contains('community'));
    await db.close();
  });

  test('启用：生成加密副本与密钥；重启替换主库后必须带密钥才能打开', () async {
    final plain = AppDatabase.file(File(dbPath));
    await plain.customStatement("INSERT INTO categories (name) VALUES ('餐饮')");
    final msg = await svc.prepareEnable(plain);
    expect(msg, contains('重启'));
    expect(await svc.state(), DbEncryptionService.stateEnabling);
    expect(await svc.isPending(), isTrue);
    expect(File('$dbPath.enc.tmp').existsSync(), isTrue);
    final key = await store.read(DbEncryptionService.keyName);
    expect(key, isNotNull);
    await plain.close();

    final resolved = await svc.resolveKeyOnStartup();
    expect(resolved, key);
    expect(await svc.state(), DbEncryptionService.stateEncrypted);
    expect(await svc.isEncrypted(), isTrue);
    expect(File('$dbPath.enc.tmp').existsSync(), isFalse);

    final enc = AppDatabase.file(File(dbPath), cipherKey: resolved);
    final cats = await enc.select(enc.categories).get();
    expect(cats.map((c) => c.name).toList(), ['餐饮']);
    expect(await enc.cipherVersion(), contains('community'));
    await enc.close();

    // 下次启动仍返回同一密钥
    expect(await svc.resolveKeyOnStartup(), key);

    // 无密钥打开：读操作失败（file is not a database）
    final wrong = AppDatabase.file(File(dbPath));
    await expectLater(wrong.select(wrong.categories).get(), throwsA(anything));
    try {
      await wrong.close();
    } catch (_) {}
  });

  test('关闭加密：生成明文副本；重启替换主库并删除密钥，恢复明文可读', () async {
    final key = await setupEncrypted();
    final enc = AppDatabase.file(File(dbPath), cipherKey: key);
    final msg = await svc.prepareDisable(enc);
    expect(msg, contains('重启'));
    expect(await svc.state(), DbEncryptionService.stateDisabling);
    expect(File('$dbPath.plain.tmp').existsSync(), isTrue);
    await enc.close();

    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await svc.state(), DbEncryptionService.statePlain);
    expect(await svc.isEncrypted(), isFalse);
    expect(await store.read(DbEncryptionService.keyName), isNull);
    expect(File('$dbPath.plain.tmp').existsSync(), isFalse);

    final plain = AppDatabase.file(File(dbPath));
    final cats = await plain.select(plain.categories).get();
    expect(cats.map((c) => c.name).toList(), ['餐饮']);
    await plain.close();
  });

  test('状态校验：已加密不可再启用，明文不可关闭，有未完成切换时拒绝新操作', () async {
    final plain = AppDatabase.file(File(dbPath));
    await expectLater(svc.prepareDisable(plain), throwsStateError);
    await plain.close();

    final key = await setupEncrypted();
    final enc = AppDatabase.file(File(dbPath), cipherKey: key);
    await expectLater(svc.prepareEnable(enc), throwsStateError);
    await enc.close();

    // pending 状态拒绝新操作
    await writeState(DbEncryptionService.stateEnabling);
    final db2 = AppDatabase.file(File(dbPath), cipherKey: key);
    await expectLater(svc.prepareDisable(db2), throwsStateError);
    await db2.close();
  });

  test('崩溃/异常恢复：enabling 缺副本 → 回退明文并清理残留密钥；encrypted 缺密钥 → 抛 StateError', () async {
    await store.write(DbEncryptionService.keyName, 'orphan-key');
    await writeState(DbEncryptionService.stateEnabling);
    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await svc.state(), DbEncryptionService.statePlain);
    expect(await store.read(DbEncryptionService.keyName), isNull);

    await writeState(DbEncryptionService.stateEncrypted);
    await expectLater(svc.resolveKeyOnStartup(), throwsStateError);
  });

  test('明文启动走快路径：不访问安全存储（残留密钥不阻塞启动）', () async {
    await store.write(DbEncryptionService.keyName, 'stale-key');
    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await store.read(DbEncryptionService.keyName), 'stale-key');
    expect(File('$dbPath.state').readAsStringSync(), DbEncryptionService.statePlain);
  });

  test('旧版状态从安全存储一次性迁移到状态文件', () async {
    await store.write(DbEncryptionService.stateName, DbEncryptionService.stateEnabling);
    expect(await svc.state(), DbEncryptionService.stateEnabling);
    expect(File('$dbPath.state').readAsStringSync(), DbEncryptionService.stateEnabling);
  });

  test('密钥生成：256-bit 随机、base64url、不含引号', () {
    final a = DbEncryptionService.generateKey();
    final b = DbEncryptionService.generateKey();
    expect(a, isNot(b));
    expect(base64Url.decode(a).length, 32);
    expect(a.contains("'"), isFalse);
  });
}
