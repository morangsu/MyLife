part of 'cloud_sync_service.dart';

/// 云同步服务：同步密钥读取/生成/导入/旋转（从主文件拆出）。
extension CloudSyncServiceKeys on CloudSyncService {
  Future<Uint8List> readSyncKeyBytesImpl() async {
    final raw = await store.readSyncKey();
    if (raw == null || raw.isEmpty) {
      throw const CloudSyncException('本机还没有同步密钥，请先生成或导入密钥；旧版口令备份可用「旧版口令恢复」');
    }
    final key = SyncKeyCodec.tryDecodeBytes(raw);
    if (key == null) throw const CloudSyncException('本机同步密钥损坏，请重新生成或导入');
    return key;
  }

  /// 读取或首次生成 256-bit 同步密钥；返回可展示/复制/生成二维码的规范文本。
  Future<String> ensureSyncKeyImpl() async {
    final raw = await store.readSyncKey();
    if (raw != null && raw.isNotEmpty) {
      final bytes = SyncKeyCodec.tryDecodeBytes(raw);
      if (bytes != null) return SyncKeyCodec.encode(bytes);
    }
    final text = SyncKeyCodec.generate();
    await store.writeSyncKey(text);
    return text;
  }

  /// 当前同步密钥文本（未生成返回 null）。
  Future<String?> syncKeyTextImpl() async {
    final raw = await store.readSyncKey();
    if (raw == null || raw.isEmpty) return null;
    final bytes = SyncKeyCodec.tryDecodeBytes(raw);
    return bytes == null ? null : SyncKeyCodec.encode(bytes);
  }

  /// 导入另一台设备分享的同步密钥（扫码或粘贴文本；容忍空白/换行）。
  Future<String> importSyncKeyImpl(String text) async {
    final bytes = SyncKeyCodec.tryDecodeBytes(text);
    if (bytes == null) throw const CloudSyncException('同步密钥格式不正确（应为 mylife-sync-key:v1:…）');
    final encoded = SyncKeyCodec.encode(bytes);
    await store.writeSyncKey(encoded);
    return encoded;
  }

  /// 重新生成随机同步密钥（旧远端备份需旧密钥解密；GitHub/Gitee 历史提交仍保留旧密文）。
  Future<String> rotateSyncKeyImpl() async {
    final text = SyncKeyCodec.generate();
    await store.writeSyncKey(text);
    return text;
  }
}
