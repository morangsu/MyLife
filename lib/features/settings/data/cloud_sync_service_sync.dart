part of 'cloud_sync_service.dart';

/// 云同步服务：增量同步、上传与云端恢复主流程（从主文件拆出）。
extension CloudSyncServiceSync on CloudSyncService {
  Future<SyncReport> syncIncrementalImpl() async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      final rawStorage = p.storage;
      if (rawStorage is! CloudObjectStorage) throw const CloudSyncException('当前同步存储不支持增量同步');
      final storage = rawStorage as CloudObjectStorage;
      final keyText = await ensureSyncKey();
      final key = SyncKeyCodec.tryDecodeBytes(keyText)!;
      final hasManifest = await storage.readObject(IncrementalSyncEngine.manifestObject) != null;
      if (!hasManifest) {
        final legacy = await p.storage.download();
        if (legacy != null && legacy.isNotEmpty) {
          final tmp = File('${Directory.systemTemp.path}/mylife_legacy_cloud_${DateTime.now().microsecondsSinceEpoch}.backup');
          try {
            await tmp.writeAsBytes(legacy);
            await backup.mergeBackup(tmp, key: key);
          } finally {
            try {
              if (await tmp.exists()) await tmp.delete();
            } catch (_) {}
          }
        }
      }
      final engine = IncrementalSyncEngine(db: backup.db, clock: backup.clock, storage: storage, syncKey: key);
      final report = await engine.sync();
      final media = await _syncMedia(storage, key);
      await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
      await store.saveLastConflicts(report.conflictDetails);
      return SyncReport(
        bootstrapped: report.bootstrapped,
        uploadedDelta: report.uploadedDelta || media.uploadedEntries > 0,
        appliedOps: report.appliedOps + media.applied,
        uploadedOps: report.uploadedOps + media.uploadedEntries,
        conflicts: report.conflicts,
        uploadedBytes: report.uploadedBytes,
        generation: report.generation,
        conflictDetails: report.conflictDetails,
      );
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }

  /// 上传：始终用应用生成的 256-bit 同步密钥加密为 v3 .backup 容器后上传（不传明文）。
  /// 若本机已使用增量同步，同时重建新的增量基线代次，保证其他设备可继续增量同步。
  Future<int> uploadImpl() async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      final keyText = await ensureSyncKey();
      final key = SyncKeyCodec.tryDecodeBytes(keyText)!;
      final bytes = await backup.exportEncryptedBytesWithKey(key);
      await p.storage.upload(bytes);
      if (p.storage is CloudObjectStorage) {
        final initialized = await AppSettingsService(backup.db, backup.clock).getInt(IncrementalSyncEngine.generationKey);
        if (initialized != null) {
          final engine = IncrementalSyncEngine(
            db: backup.db,
            clock: backup.clock,
            storage: p.storage as CloudObjectStorage,
            syncKey: key,
          );
          await engine.resetBaseline();
          await _syncMedia(p.storage as CloudObjectStorage, key);
        }
      }
      await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
      return bytes.length;
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }

  /// 下载并解密恢复：默认用本机同步密钥（v3 容器）；
  /// 已启用增量同步时，合并恢复=拉取远端增量并发布本地变更，覆盖恢复=加载远端基线+全部增量；
  /// [legacyPassphrase] 仅用于兼容旧版 v1/v2 口令加密的远端备份。
  Future<String> restoreFromCloudImpl({required bool merge, String? legacyPassphrase}) async {
    if (_syncBusy) throw const CloudSyncException('同步正在进行中，请稍候');
    _syncBusy = true;
    RandomAccessFile? syncLock;
    try {
      syncLock = await _acquireGlobalSyncLock();
      final p = await _prepare();
      if (legacyPassphrase == null || legacyPassphrase.isEmpty) {
        final rawStorage = p.storage;
        if (rawStorage is CloudObjectStorage) {
          final st = rawStorage as CloudObjectStorage;
          Uint8List? manifestBytes;
          try {
            manifestBytes = await st.readObject(IncrementalSyncEngine.manifestObject);
          } catch (_) {}
          Uint8List? key;
          var valid = false;
          if (manifestBytes != null) {
            try {
              key = await readSyncKeyBytes();
              final clear = await BackupCrypto.decryptWithKey(manifestBytes, key);
              final decoded = jsonDecode(utf8.decode(clear));
              valid = decoded is Map && decoded['proto'] == 1 && decoded['generation'] is num && decoded['baseFile'] is String;
            } catch (_) {
              valid = false;
            }
          }
          if (valid && key != null) {
            final engine = IncrementalSyncEngine(db: backup.db, clock: backup.clock, storage: st, syncKey: key);
            if (merge) {
              final r = await engine.sync();
              final m = await _syncMedia(st, key);
              await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
              return '增量同步完成：应用 ${r.appliedOps + m.applied} 条远端变更${r.uploadedDelta || m.uploadedEntries > 0 ? '，上传 ${r.uploadedOps + m.uploadedEntries} 条本地变更' : ''}${r.conflicts > 0 ? '，冲突合并 ${r.conflicts} 处' : ''}';
            }
            final r = await engine.overwriteFromRemote();
            await backup.db.customStatement('DELETE FROM attachments');
            final m = await _syncMedia(st, key);
            await store.kv.write(CloudSyncStore.lastUploadKey, DateTime.now().millisecondsSinceEpoch.toString());
            return '增量覆盖恢复完成：应用 ${r.appliedOps + m.applied} 条远端变更${r.conflicts > 0 ? '，冲突合并 ${r.conflicts} 处' : ''}';
          }
        }
      }
      final bytes = await p.storage.download();
      if (bytes == null || bytes.isEmpty) throw const CloudSyncException('云端还没有备份文件，请先上传');
      final tmp = File('${Directory.systemTemp.path}/mylife_cloud_${DateTime.now().microsecondsSinceEpoch}.backup');
      try {
        await tmp.writeAsBytes(bytes);
        if (legacyPassphrase != null && legacyPassphrase.isNotEmpty) {
          return merge
              ? await backup.mergeBackup(tmp, password: legacyPassphrase)
              : await backup.importBackup(tmp, password: legacyPassphrase);
        }
        final key = await readSyncKeyBytes();
        return merge
            ? await backup.mergeBackup(tmp, key: key)
            : await backup.importBackup(tmp, key: key);
      } finally {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    } finally {
      _syncBusy = false;
      await _releaseGlobalSyncLock(syncLock);
    }
  }
}
