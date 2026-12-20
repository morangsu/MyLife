part of 'incremental_sync_engine.dart';

/// 增量同步引擎：手动基线与加密 JSON 等动作（从主文件拆出）。
extension IncrementalSyncEngineOps on IncrementalSyncEngine {
  /// 手动“上传完整备份”后重建增量基线：提升 generation，旧增量/旧基线保留但不再引用。
  Future<SyncReport> resetBaselineImpl() async {
    if (_busy) throw const SyncException('同步正在进行中');
    _busy = true;
    try {
      if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
      _deviceId = await _resolveDeviceId();
      await _loadSchemas();
      final now = clock.now().millisecondsSinceEpoch;
      var nextGen = 1;
      final oldRec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
      SyncManifest? oldManifest;
      if (oldRec != null) {
        oldManifest = SyncManifest.fromJson(await _decryptJson(oldRec.bytes));
        nextGen = oldManifest.generation + 1;
      }
      await _ensureSyncItems();
      final rowsByTable = await _snapshotBaseRows(now: now, resetRev: true);
      final baseFile = 'base-$nextGen.bin';
      final baseBytes = await _encryptJson({'proto': 1, 'generation': nextGen, 'createdAt': now, 'rows': rowsByTable});
      await storage.writeObject(baseFile, baseBytes);
      final manifest = SyncManifest(generation: nextGen, baseFile: baseFile, deltas: [], updatedAt: now);
      final ok = await storage.writeObjectCas(IncrementalSyncEngine.manifestObject, await _encryptJson(manifest.toJson()), oldRec?.version);
      if (!ok) throw const SyncException('同步基线被并发更新，请重试');
      final verifyRec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
      if (verifyRec == null) throw const SyncException('同步基线清单写入失败');
      final verify = SyncManifest.fromJson(await _decryptJson(verifyRec.bytes));
      if (verify.generation != nextGen || verify.baseFile != baseFile) {
        throw const SyncException('同步基线被并发更新，请重试');
      }
      await db.customStatement("DELETE FROM sync_items WHERE state = 'deleted' AND base_json IS NULL");
      await _setSetting(IncrementalSyncEngine.generationKey, '$nextGen');
      await _setSetting(IncrementalSyncEngine.baseFileKey, baseFile);
      await _writeCursors({});
      await _setSetting(IncrementalSyncEngine.lastSyncAtKey, '$now');
      if (oldManifest != null) {
        final oldFiles = <String>{oldManifest.baseFile, for (final d in oldManifest.deltas) d.file}..remove(baseFile);
        for (final f in oldFiles) {
          try {
            await storage.deleteObject(f);
          } catch (_) {}
        }
      }
      return SyncReport(bootstrapped: true, generation: nextGen, uploadedBytes: baseBytes.length);
    } finally {
      _busy = false;
    }
  }

  /// 从远端增量清单整体覆盖恢复：清空本地业务表/影子状态后加载当前基线并回放清单内全部增量。
  Future<SyncReport> overwriteFromRemoteImpl() async {
    if (_busy) throw const SyncException('同步正在进行中');
    _busy = true;
    try {
      if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
      _deviceId = await _resolveDeviceId();
      _conflicts = 0;
      _conflictDetails.clear();
      _appliedOps = 0;
      await _loadSchemas();
      final raw = await storage.readObject(IncrementalSyncEngine.manifestObject);
      if (raw == null) throw const SyncException('远端没有增量同步清单');
      final manifest = SyncManifest.fromJson(await _decryptJson(raw));
      final baseBytes = await storage.readObject(manifest.baseFile);
      if (baseBytes == null) throw SyncException('缺少同步基线文件 ${manifest.baseFile}');
      final payload = await _decryptJson(baseBytes);
      final now = clock.now().millisecondsSinceEpoch;
      await db.transaction(() async {
        await db.customStatement('PRAGMA defer_foreign_keys = ON');
        for (final spec in syncTableSpecs.reversed) {
          await db.customStatement('DELETE FROM "${spec.entity}"');
        }
        await db.customStatement('DELETE FROM sync_items');
      });
      _itemsByKey.clear();
      _itemsByGid.clear();
      await _applyBasePayload(payload, now);
      final cursors = <String, int>{};
      for (final ref in manifest.deltas) {
        final bytes = await storage.readObject(ref.file);
        if (bytes == null) throw SyncException('缺少增量文件 ${ref.file}');
        final delta = SyncDelta.fromJson(await _decryptJson(bytes));
        if (delta.generation != manifest.generation) throw const SyncException('增量文件代次不匹配');
        if (delta.ops.isNotEmpty) await _applyRemoteOps(delta.ops);
        cursors[ref.deviceId] = ref.seq;
      }
      await _setSetting(IncrementalSyncEngine.generationKey, '${manifest.generation}');
      await _setSetting(IncrementalSyncEngine.baseFileKey, manifest.baseFile);
      await _writeCursors(cursors);
      await _setSetting(IncrementalSyncEngine.lastSyncAtKey, '$now');
      return SyncReport(appliedOps: _appliedOps, conflicts: _conflicts, generation: manifest.generation, conflictDetails: List.unmodifiable(_conflictDetails));
    } finally {
      _busy = false;
    }
  }

  Future<Map<String, int>> readCursorsImpl() async {
    final raw = await _settings.get(IncrementalSyncEngine.cursorsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw);
      if (m is Map) return {for (final e in m.entries) e.key.toString(): (e.value as num).toInt()};
    } catch (_) {}
    return {};
  }

  Future<void> writeCursorsImpl(Map<String, int> cursors) => _settings.set(IncrementalSyncEngine.cursorsKey, jsonEncode(cursors));

  Future<void> setSettingImpl(String key, String value) => _settings.set(key, value);

  Future<Uint8List> encryptJsonImpl(Object json) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(json)));
    return BackupCrypto.encryptWithKey(plain, syncKey);
  }

  Future<Map<String, dynamic>> decryptJsonImpl(Uint8List bytes) async {
    final clear = await BackupCrypto.decryptWithKey(bytes, syncKey);
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map) throw const SyncException('同步文件格式不正确');
    return decoded.cast<String, dynamic>();
  }
}
