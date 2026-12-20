import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../../core/database/sqlite_vector_loader.dart';

/// App 启动入口：结算未完成切换并读取密钥（如有），以 SQLCipher 打开数据库。
Future<AppDatabase> openAppDatabase({EncryptionKeyStore? keyStore, DbEncryptionService? service}) async {
  final svc = service ?? DbEncryptionService(keyStore ?? SecureEncryptionKeyStore());
  final key = await svc.resolveKeyOnStartup();
  final encrypted = key != null && key.isNotEmpty;
  // 仅未加密时注册 sqlite-vector（sqlite3_auto_extension 为进程级 C 全局：
  // 加密库在 sqlite3_open 时先执行 auto extension、早于 setup 的 PRAGMA key，会报 file is not a database）。
  if (!encrypted) ensureSqliteVectorLoaded();
  // 复用已解析的数据库路径，避免 drift 后台 isolate 再次调用 path_provider
  final path = await svc.databasePath();
  return AppDatabase.open(cipherKey: key, databasePath: path);
}

abstract class EncryptionKeyStore {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}

/// 生产：密钥与切换状态保存在系统安全存储（Android Keystore / iOS Keychain）。
class SecureEncryptionKeyStore implements EncryptionKeyStore {
  final FlutterSecureStorage _storage;
  SecureEncryptionKeyStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String name) => _storage.read(key: name);
  @override
  Future<void> write(String name, String value) => _storage.write(key: name, value: value);
  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}

class MemoryEncryptionKeyStore implements EncryptionKeyStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String name) async => data[name];
  @override
  Future<void> write(String name, String value) async {
    data[name] = value;
  }

  @override
  Future<void> delete(String name) async {
    data.remove(name);
  }
}

/// 本地数据库加密（§5.9 / §10 / §12）：SQLCipher + 系统安全存储托管密钥（AI 不可触达）。
///
/// 切换采用「导出副本 → 重启时原子替换」的两阶段状态机，避免运行中替换打开的文件：
/// - plain → enabling：ATTACH + sqlcipher_export 生成加密副本 .enc.tmp，保存随机 256-bit 密钥；
/// - enabling → encrypted（下次启动 resolveKeyOnStartup）：删除明文主库及 -wal/-shm，替换为加密副本；
/// - encrypted → disabling：ATTACH KEY '' + sqlcipher_export 生成明文副本 .plain.tmp；
/// - disabling → plain（下次启动）：替换主库并删除密钥。
class DbEncryptionService {
  static const String keyName = dbEncryptionKeyStorageName;
  static const String stateName = 'mylife.db.enc.state';
  static const String dbFileName = 'my_life.sqlite';
  static const String statePlain = 'plain';
  static const String stateEnabling = 'enabling';
  static const String stateEncrypted = 'encrypted';
  static const String stateDisabling = 'disabling';

  final EncryptionKeyStore store;
  final Future<String> Function()? dbPathOverride;

  DbEncryptionService(this.store, {this.dbPathOverride});

  String? _dbPathCache;

  Future<String> _dbPath() async {
    if (_dbPathCache != null) return _dbPathCache!;
    final String path;
    if (dbPathOverride != null) {
      path = await dbPathOverride!();
    } else {
      final dir = await getApplicationDocumentsDirectory();
      path = p.join(dir.path, dbFileName);
    }
    _dbPathCache = path;
    return path;
  }

  /// 供 AppDatabase.open 复用同一次路径解析（避免后台 isolate 再次走 path_provider）。
  Future<String> databasePath() => _dbPath();

  static String _q(String s) => s.replaceAll("'", "''");

  /// 生成随机 256-bit 密钥（base64url，无特殊引号字符）。
  static String generateKey() {
    final rnd = Random.secure();
    final bytes = Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
    return base64UrlEncode(bytes);
  }

  Future<String> state() async {
    try {
      final f = await _stateFile();
      if (f.existsSync()) {
        final raw = f.readAsStringSync().trim();
        if (_validStates.contains(raw)) return raw;
      }
    } catch (_) {}
    // 首次运行：从旧版安全存储迁移状态（一次性）；此后明文启动不再触碰安全存储
    var legacy = statePlain;
    try {
      legacy = (await store.read(stateName)) ?? statePlain;
    } catch (_) {}
    if (!_validStates.contains(legacy)) legacy = statePlain;
    try {
      await _writeState(legacy);
    } catch (_) {}
    return legacy;
  }
  Future<bool> isEncrypted() async => (await state()) == stateEncrypted;
  Future<bool> isPending() async {
    final s = await state();
    return s == stateEnabling || s == stateDisabling;
  }

  Future<String> pendingLabel() async {
    final s = await state();
    if (s == stateEnabling) return '加密切换待生效（重启 App 完成加密）';
    if (s == stateDisabling) return '解密切换待生效（重启 App 关闭加密）';
    return '';
  }

  /// 第一步：生成加密副本并保存密钥（状态 plain → enabling）。重启 App 后生效。
  Future<String> prepareEnable(AppDatabase db) async {
    final s = await state();
    if (s == stateEncrypted) throw StateError('本地加密已开启');
    if (s != statePlain) throw StateError('有未完成的切换，请先重启 App');
    final dbPath = await _dbPath();
    final tmp = '$dbPath.enc.tmp';
    final tmpFile = File(tmp);
    if (tmpFile.existsSync()) tmpFile.deleteSync();
    final key = generateKey();
    await db.customStatement("ATTACH DATABASE '${_q(tmp)}' AS encrypted KEY '${_q(key)}'");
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
    await store.write(keyName, key);
    await _writeState(stateEnabling);
    return '已生成加密副本；请完全退出并重启 App 完成切换，之后数据库将以 SQLCipher 加密存储';
  }

  /// 第一步：生成明文副本（状态 encrypted → disabling）。重启 App 后生效。
  Future<String> prepareDisable(AppDatabase db) async {
    final s = await state();
    if (s == statePlain) throw StateError('当前未开启本地加密');
    if (s != stateEncrypted) throw StateError('有未完成的切换，请先重启 App');
    final dbPath = await _dbPath();
    final tmp = '$dbPath.plain.tmp';
    final tmpFile = File(tmp);
    if (tmpFile.existsSync()) tmpFile.deleteSync();
    await db.customStatement("ATTACH DATABASE '${_q(tmp)}' AS plaintext KEY ''");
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
    await _writeState(stateDisabling);
    return '已生成未加密副本；请完全退出并重启 App 关闭加密（重启后密钥将被删除）';
  }

  static void _deleteDbFamily(String dbPath) {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final f = File('$dbPath$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }

  /// 状态存放在 db 文件旁的非敏感状态文件（如 my_life.sqlite.state），
  /// 使默认明文启动完全跳过系统安全存储（冷启动省 ~100ms）；首次运行自动从旧版安全存储迁移。
  Future<File> _stateFile() async => File('${await _dbPath()}.state');

  static const List<String> _validStates = [statePlain, stateEnabling, stateEncrypted, stateDisabling];

  Future<void> _writeState(String s) async {
    final f = await _stateFile();
    // 同步写/读极小状态文件：避免冷启动首次 async dart:io 初始化开销（实测 ~70ms）
    f.writeAsStringSync(s, flush: true);
  }

  /// 启动时结算未完成的切换；返回用于打开主库的 SQLCipher 密钥（null=明文/解密后）。
  /// 明文状态不访问系统安全存储（残留密钥不影响明文数据安全，下次切换会覆盖/清理）。
  Future<String?> resolveKeyOnStartup() async {
    final s = await state();
    if (s == statePlain) return null;
    final dbPath = await _dbPath();
    if (s == stateEnabling) {
      final tmp = File('$dbPath.enc.tmp');
      final key = await store.read(keyName);
      if (tmp.existsSync() && key != null && key.isNotEmpty) {
        _deleteDbFamily(dbPath);
        tmp.renameSync(dbPath);
        await _writeState(stateEncrypted);
        return key;
      }
      // 副本缺失/密钥缺失：回退明文，清理残留密钥
      await store.delete(keyName);
      await _writeState(statePlain);
      return null;
    }
    if (s == stateDisabling) {
      final tmp = File('$dbPath.plain.tmp');
      if (tmp.existsSync()) {
        _deleteDbFamily(dbPath);
        tmp.renameSync(dbPath);
      }
      await store.delete(keyName);
      await _writeState(statePlain);
      return null;
    }
    if (s == stateEncrypted) {
      final key = await store.read(keyName);
      if (key == null || key.isEmpty) throw StateError('加密状态缺少密钥，无法打开数据库');
      return key;
    }
    return null;
  }
}
