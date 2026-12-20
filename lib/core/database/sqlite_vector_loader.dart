import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:sqlite3/sqlite3.dart' as sqlite3;

bool _loaded = false;
bool _failed = false;

/// 是否已成功注册 sqlite-vector 扩展（sqlite3_auto_extension）。
bool get sqliteVectorAvailable => _loaded;

/// 通过 sqlite3_auto_extension 注册 sqlite-vector 扩展：必须在打开**未加密**数据库之前调用。
/// 加密库（SQLCipher）不注册：auto extension 在 sqlite3_open 时执行、早于 PRAGMA key，会报
/// "file is not a database"；此时检索层自动降级 Dart 余弦（设计 S-02 / §5.9 兼容性结论）。
bool ensureSqliteVectorLoaded() {
  if (_loaded) return true;
  if (_failed) return false;
  try {
    final lib = _openVectorLibrary();
    sqlite3.sqlite3.ensureExtensionLoaded(
      sqlite3.SqliteExtension.inLibrary(lib, 'sqlite3_vector_init'),
    );
    _loaded = true;
    if (kDebugMode) debugPrint('[perf] sqlite_vector loaded');
    return true;
  } catch (e) {
    _failed = true;
    if (kDebugMode) debugPrint('[perf] sqlite_vector unavailable: $e');
    return false;
  }
}

DynamicLibrary _openVectorLibrary() {
  if (Platform.isAndroid) {
    return DynamicLibrary.open('libsqlite_vector.so');
  }
  if (Platform.isWindows) {
    final env = Platform.environment['SQLITE_VECTOR_LIB'];
    if (env != null && env.isNotEmpty) return DynamicLibrary.open(env);
    for (final c in [
      '${Directory.current.path}\\tool\\native\\vector_windows_x64.dll',
      'tool/native/vector_windows_x64.dll',
    ]) {
      if (File(c).existsSync()) return DynamicLibrary.open(c);
    }
    return DynamicLibrary.open('vector_windows_x64.dll');
  }
  if (Platform.isLinux) return DynamicLibrary.open('libsqlite_vector.so');
  if (Platform.isMacOS) return DynamicLibrary.open('libsqlite_vector.dylib');
  throw UnsupportedError('sqlite_vector unsupported on ${Platform.operatingSystem}');
}
