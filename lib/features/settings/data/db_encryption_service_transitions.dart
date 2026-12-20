part of 'db_encryption_service.dart';

/// 本地数据库加密：两阶段切换与启动结算实现（从主文件拆出）。
extension DbEncryptionTransitions on DbEncryptionService {
  Future<String> prepareEnableImpl(AppDatabase db) async {
    final s = await state();
    if (s == DbEncryptionService.stateEncrypted) throw StateError('本地加密已开启');
    if (s != DbEncryptionService.statePlain && s != DbEncryptionService.stateDisabled) throw StateError('有未完成的切换，请先重启 App');
    final dbPath = await _dbPath();
    final tmp = '$dbPath.enc.tmp';
    final tmpFile = File(tmp);
    if (tmpFile.existsSync()) tmpFile.deleteSync();
    final key = DbEncryptionService.generateKey();
    await db.customStatement("ATTACH DATABASE '${DbEncryptionService._q(tmp)}' AS encrypted KEY '${DbEncryptionService._q(key)}'");
    try {
      await db.customStatement("SELECT sqlcipher_export('encrypted')");
      await db.customStatement('PRAGMA encrypted.user_version = ${db.schemaVersion}');
      await db.customStatement('DETACH DATABASE encrypted');
    } catch (_) {
      try {
        await db.customStatement('DETACH DATABASE encrypted');
      } catch (_) {}
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      rethrow;
    }
    await store.write(DbEncryptionService.keyName, key);
    await _writeState(DbEncryptionService.stateEnabling);
    return '已生成加密副本；请完全退出并重启 App 完成切换，之后数据库将以 SQLCipher 加密存储';
  }

  Future<String> prepareDisableImpl(AppDatabase db) async {
    final s = await state();
    if (s == DbEncryptionService.statePlain || s == DbEncryptionService.stateDisabled) throw StateError('当前未开启本地加密');
    if (s != DbEncryptionService.stateEncrypted) throw StateError('有未完成的切换，请先重启 App');
    final dbPath = await _dbPath();
    final tmp = '$dbPath.plain.tmp';
    final tmpFile = File(tmp);
    if (tmpFile.existsSync()) tmpFile.deleteSync();
    await db.customStatement("ATTACH DATABASE '${DbEncryptionService._q(tmp)}' AS plaintext KEY ''");
    try {
      await db.customStatement("SELECT sqlcipher_export('plaintext')");
      await db.customStatement('PRAGMA plaintext.user_version = ${db.schemaVersion}');
      await db.customStatement('DETACH DATABASE plaintext');
    } catch (_) {
      try {
        await db.customStatement('DETACH DATABASE plaintext');
      } catch (_) {}
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      rethrow;
    }
    await _writeState(DbEncryptionService.stateDisabling);
    return '已生成未加密副本；请完全退出并重启 App 关闭加密（重启后密钥将被删除）';
  }

  Future<String?> resolveKeyOnStartupLockedImpl() async {
    var s = await state();
    if (s == DbEncryptionService.stateDisabled) return null;
    final dbPath = await _dbPath();
    if (s == DbEncryptionService.stateEncrypted) {
      final key = await store.read(DbEncryptionService.keyName);
      if (key == null || key.isEmpty) throw StateError('加密状态缺少密钥，无法打开数据库');
      return key;
    }
    if (s == DbEncryptionService.stateEnabling) {
      final tmp = File('$dbPath.enc.tmp');
      final key = await store.read(DbEncryptionService.keyName);
      if (tmp.existsSync() && key != null && key.isNotEmpty) {
        DbEncryptionService._deleteDbFamily(dbPath);
        tmp.renameSync(dbPath);
        await _writeState(DbEncryptionService.stateEncrypted);
        return key;
      }
      // 副本或密钥缺失：清理残留并从明文重试默认加密
      await store.delete(DbEncryptionService.keyName);
      if (tmp.existsSync()) tmp.deleteSync();
      await _writeState(DbEncryptionService.statePlain);
      s = DbEncryptionService.statePlain;
    }
    if (s == DbEncryptionService.stateDisabling) {
      final tmp = File('$dbPath.plain.tmp');
      if (tmp.existsSync()) {
        DbEncryptionService._deleteDbFamily(dbPath);
        tmp.renameSync(dbPath);
      }
      await store.delete(DbEncryptionService.keyName);
      await _writeState(DbEncryptionService.stateDisabled);
      return null;
    }
    if (s == DbEncryptionService.statePlain) return _autoEnableDefault(dbPath);
    return null;
  }

  Future<String> autoEnableDefaultImpl(String dbPath) async {
    final dbFile = File(dbPath);
    if (!dbFile.existsSync()) {
      final key = DbEncryptionService.generateKey();
      await store.write(DbEncryptionService.keyName, key);
      await _writeState(DbEncryptionService.stateEncrypted);
      return key;
    }
    final header = DbEncryptionService._readHeader(dbFile);
    if (!DbEncryptionService._isPlainSqliteHeader(header)) {
      throw StateError('数据库状态为明文但文件头不是未加密 SQLite，已停止自动加密以避免数据损坏');
    }
    final tmp = File('$dbPath.enc.tmp');
    if (tmp.existsSync()) tmp.deleteSync();
    final key = DbEncryptionService.generateKey();
    sqlite3.Database? raw;
    try {
      raw = sqlite3.sqlite3.open(dbPath);
      final uv = (raw.select('PRAGMA user_version').first.values.first as num?)?.toInt() ?? 0;
      raw.execute("ATTACH DATABASE '" + DbEncryptionService._q(tmp.path) + "' AS encrypted KEY '" + DbEncryptionService._q(key) + "'");
      try {
        raw.execute("SELECT sqlcipher_export('encrypted')");
        if (uv > 0) raw.execute('PRAGMA encrypted.user_version = $uv');
        raw.execute('DETACH DATABASE encrypted');
      } catch (_) {
        try {
          raw.execute('DETACH DATABASE encrypted');
        } catch (_) {}
        if (tmp.existsSync()) tmp.deleteSync();
        rethrow;
      }
    } finally {
      raw?.dispose();
    }
    if (!tmp.existsSync() || tmp.lengthSync() == 0) {
      if (tmp.existsSync()) tmp.deleteSync();
      throw StateError('自动加密迁移失败：未生成加密副本');
    }
    if (DbEncryptionService._isPlainSqliteHeader(DbEncryptionService._readHeader(tmp))) {
      tmp.deleteSync();
      throw StateError('自动加密迁移失败：加密副本仍是明文头');
    }
    await store.write(DbEncryptionService.keyName, key);
    await _writeState(DbEncryptionService.stateEnabling);
    DbEncryptionService._deleteDbFamily(dbPath);
    tmp.renameSync(dbPath);
    await _writeState(DbEncryptionService.stateEncrypted);
    return key;
  }
}
