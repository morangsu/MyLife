import 'dart:typed_data';

/// 带版本（WebDAV ETag / GitHub/Gitee sha）的对象读取结果；version 为空表示服务端未提供条件写版本。
class CloudObjectRecord {
  final Uint8List bytes;
  final String? version;
  const CloudObjectRecord(this.bytes, this.version);
}

/// 支持派生对象路径的云存储（增量同步使用 `<配置路径>.d/<name>`）。
abstract class CloudObjectStorage {
  Future<Uint8List?> readObject(String name);
  Future<void> writeObject(String name, Uint8List bytes);

  /// 读到对象内容及其版本（用于条件写）；默认无版本能力。
  Future<CloudObjectRecord?> readObjectRecord(String name) async {
    final bytes = await readObject(name);
    return bytes == null ? null : CloudObjectRecord(bytes, null);
  }

  /// 条件写：expectedVersion 非空时仅当远端版本仍匹配才写入；为空时按新建/无条件（由实现决定）。
  /// 返回 false 表示版本冲突；默认回退普通写并返回 true（由上层回读校验兜底）。
  Future<bool> writeObjectCas(String name, Uint8List bytes, String? expectedVersion) async {
    await writeObject(name, bytes);
    return true;
  }

  /// 删除对象（GC 用，best effort）；默认不支持返回 false。
  Future<bool> deleteObject(String name) async => false;
}
