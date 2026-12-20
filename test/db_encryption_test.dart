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
    expect(await svc.state(), DbEncryptionService.stateDisabled);
    expect(await svc.isEncrypted(), isFalse);
    expect(await store.read(DbEncryptionService.keyName), isNull);
    expect(File('$dbPath.plain.tmp').existsSync(), isFalse);
    // 显式关闭后再次启动仍保持明文
    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await svc.state(), DbEncryptionService.stateDisabled);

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

  test('崩溃/异常恢复：enabling 缺副本 → 清理残留并重新默认加密；encrypted 缺密钥 → 抛 StateError', () async {
    await store.write(DbEncryptionService.keyName, 'orphan-key');
    await writeState(DbEncryptionService.stateEnabling);
    final recovered = await svc.resolveKeyOnStartup();
    expect(recovered, isNotNull);
    expect(recovered, isNot('orphan-key'));
    expect(await svc.state(), DbEncryptionService.stateEncrypted);
    expect(await store.read(DbEncryptionService.keyName), recovered);

    await writeState(DbEncryptionService.stateEncrypted);
    await store.delete(DbEncryptionService.keyName);
    await expectLater(svc.resolveKeyOnStartup(), throwsStateError);
  });

  test('默认自动开启：无数据库文件时生成密钥并标记 encrypted', () async {
    final key = await svc.resolveKeyOnStartup();
    expect(key, isNotNull);
    expect(await svc.state(), DbEncryptionService.stateEncrypted);
    expect(await store.read(DbEncryptionService.keyName), key);
    expect(await svc.isEncrypted(), isTrue);
  });

  test('已有明文数据库升级：启动自动导出加密副本并保留数据', () async {
    final plain = AppDatabase.file(File(dbPath));
    await plain.customStatement("INSERT INTO categories (name) VALUES ('餐饮')");
    await plain.close();
    await writeState(DbEncryptionService.statePlain);

    final key = await svc.resolveKeyOnStartup();
    expect(key, isNotNull);
    expect(await svc.state(), DbEncryptionService.stateEncrypted);
    expect(File('$dbPath.enc.tmp').existsSync(), isFalse);
    final header = File(dbPath).openSync();
    final bytes = header.readSync(16);
    header.closeSync();
    expect(bytes.first, isNot(0x53), reason: '迁移后文件头不应是明文 SQLite');
    final enc = AppDatabase.file(File(dbPath), cipherKey: key);
    final cats = await enc.select(enc.categories).get();
    expect(cats.map((c) => c.name).toList(), ['餐饮']);
    expect(await enc.cipherVersion(), contains('community'));
    await enc.close();
  });

  test('显式关闭后保持明文且不会在下次启动自动加密', () async {
    final key = await setupEncrypted();
    final enc = AppDatabase.file(File(dbPath), cipherKey: key);
    expect(await svc.prepareDisable(enc), contains('重启'));
    await enc.close();
    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await svc.state(), DbEncryptionService.stateDisabled);
    expect(await svc.resolveKeyOnStartup(), isNull);
    expect(await svc.state(), DbEncryptionService.stateDisabled);
    final plain = AppDatabase.file(File(dbPath));
    final cats = await plain.select(plain.categories).get();
    expect(cats.map((c) => c.name).toList(), ['餐饮']);
    await plain.close();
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
