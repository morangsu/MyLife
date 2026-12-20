part of 'sync_media_service.dart';

/// 同步媒体服务：主同步流程（快照/上传/下载/墓碑/索引合并，从主文件拆出）。
extension SyncMediaSync on SyncMediaService {
  Future<MediaSyncReport> syncImpl() async {
    if (_busy) throw const SyncException('媒体同步正在进行中');
    if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
    _busy = true;
    try {
      final remote = await _readRemoteIndex();
      final now = clock.now().millisecondsSinceEpoch;
      final blobCache = <String, Uint8List?>{};

      // 1) 先应用远端索引（新增/恢复/删除）
      final applied = await SyncMediaSyncPhases(this).applyRemoteEntriesImpl(remote, now, blobCache);

      // 2) 收集本地新增/更新/删除墓碑
      final local = await SyncMediaSyncPhases(this).collectLocalChangesImpl(remote);

      // 3) 只上传确实需要的图片/PDF 媒体 blob
      final uploadedBlobs = await SyncMediaSyncPhases(this).uploadPendingBlobsImpl(local.pendingBlobs, local.activeRemoteShas);

      // 4) 合并写回媒体索引并核对（CAS 优先；无版本能力时写后回读）
      final merged = await SyncMediaSyncPhases(this).mergeRemoteIndexImpl(remote, local.updates);

      // 5) 媒体 blob GC：墓碑对应且不再被任何 active 条目引用的 blob 可删除（墓碑保留防复活）
      // 6) 过期墓碑清理（默认 180 天；保留期内墓碑用于阻止离线设备复活）
      await SyncMediaSyncPhases(this).gcAndPruneImpl(merged.latestEntries);

      return MediaSyncReport(
        uploadedEntries: merged.uploadedEntries,
        uploadedBlobs: uploadedBlobs,
        downloadedEntries: applied.downloaded,
        appliedDeletes: applied.appliedDeletes,
      );
    } finally {
      _busy = false;
    }
  }
}
