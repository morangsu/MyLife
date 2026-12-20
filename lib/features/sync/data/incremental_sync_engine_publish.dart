part of 'incremental_sync_engine.dart';

/// 增量同步引擎：本地差异/增量发布/压缩阶段（从主文件拆出）。
extension IncrementalSyncEnginePublish on IncrementalSyncEngine {
  Future<_LocalDiff> computeLocalDiffImpl() async {
    final upserts = <SyncOp>[];
    final deletes = <SyncOp>[];
    final updates = <_ItemUpdate>[];
    for (final spec in syncTableSpecs) {
      final schema = _schemas[spec.entity]!;
      final rows = await _buildCanonicalTable(spec);
      final items = _itemsByKey.values.where((it) => it.entityType == spec.entity).toList();
      for (final it in items) {
        final cur = rows[it.localKey];
        final base = it.baseJson == null ? null : (jsonDecode(it.baseJson!) as Map).cast<String, dynamic>();
        if (cur == null) {
          if (it.state == 'active') {
            final rev = it.rev + 1;
            deletes.add(SyncOp(table: spec.entity, gid: it.gid, op: 'delete', rev: rev, deviceId: _deviceId));
            updates.add(_ItemUpdate(it, baseJson: null, rev: rev, state: 'deleted'));
          }
          continue;
        }
        final changed = <String, dynamic>{};
        if (it.state == 'deleted' || base == null) {
          for (final f in schema.fields) {
            if (!IncrementalSyncEngine._eq(cur[f], null)) changed[f] = {'old': null, 'new': cur[f]};
          }
          final rev = it.rev + 1;
          upserts.add(SyncOp(table: spec.entity, gid: it.gid, op: 'upsert', rev: rev, deviceId: _deviceId, row: cur, changed: changed));
          updates.add(_ItemUpdate(it, baseJson: jsonEncode(cur), rev: rev, state: 'active'));
        } else {
          for (final f in schema.fields) {
            if (!IncrementalSyncEngine._eq(cur[f], base[f])) changed[f] = {'old': base[f], 'new': cur[f]};
          }
          if (changed.isNotEmpty) {
            final rev = it.rev + 1;
            upserts.add(SyncOp(table: spec.entity, gid: it.gid, op: 'upsert', rev: rev, deviceId: _deviceId, row: cur, changed: changed));
            updates.add(_ItemUpdate(it, baseJson: jsonEncode(cur), rev: rev, state: 'active'));
          }
        }
      }
    }
    int cmpUpsert(SyncOp a, SyncOp b) => syncTableOrder(a.table).compareTo(syncTableOrder(b.table));
    int cmpDelete(SyncOp a, SyncOp b) => syncTableOrder(b.table).compareTo(syncTableOrder(a.table));
    upserts.sort(cmpUpsert);
    deletes.sort(cmpDelete);
    return _LocalDiff([...upserts, ...deletes], updates);
  }

  Future<SyncReport> publishLocalChangesImpl(SyncManifest manifest, Map<String, int> cursors) async {
    final diff = await _computeLocalDiff();
    if (diff.ops.isEmpty) return SyncReport(generation: manifest.generation);
    final now = clock.now().millisecondsSinceEpoch;
    final seq = (cursors[_deviceId] ?? 0) + 1;
    final delta = SyncDelta(generation: manifest.generation, deviceId: _deviceId, seq: seq, createdAt: now, ops: diff.ops);
    final bytes = await _encryptJson(delta.toJson());
    final fileName = 'delta-${manifest.generation}-$_deviceId-$seq.bin';
    await storage.writeObject(fileName, bytes);
    await _appendDeltaToManifest(manifest, SyncDeltaRef(file: fileName, deviceId: _deviceId, seq: seq, size: bytes.length, createdAt: now));
    await db.transaction(() async {
      for (final u in diff.updates) {
        u.item.baseJson = u.baseJson;
        u.item.rev = u.rev;
        u.item.state = u.state;
        u.item.syncedAt = now;
        await _saveItem(u.item);
      }
    });
    final nextCursors = {...cursors, _deviceId: seq};
    await _writeCursors(nextCursors);
    return SyncReport(
      uploadedDelta: true,
      uploadedOps: diff.ops.length,
      uploadedBytes: bytes.length,
      generation: manifest.generation,
    );
  }

  Future<void> appendDeltaToManifestImpl(SyncManifest manifest, SyncDeltaRef ref) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      final rec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
      if (rec == null) throw const SyncException('远端同步清单丢失，请重试');
      final latest = SyncManifest.fromJson(await _decryptJson(rec.bytes));
      if (latest.generation != manifest.generation) throw const SyncException('远端已切换到新的同步代次，请重试');
      if (!latest.deltas.any((d) => d.file == ref.file)) {
        latest.deltas.add(ref);
        latest.updatedAt = clock.now().millisecondsSinceEpoch;
        final ok = await storage.writeObjectCas(IncrementalSyncEngine.manifestObject, await _encryptJson(latest.toJson()), rec.version);
        if (!ok) continue;
      }
      final verifyRec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
      if (verifyRec != null) {
        final verify = SyncManifest.fromJson(await _decryptJson(verifyRec.bytes));
        if (verify.deltas.any((d) => d.file == ref.file)) return;
      }
    }
    throw const SyncException('更新远端同步清单冲突，稍后重试');
  }

  Future<int> maybeCompactImpl(int currentGeneration) async {
    final rec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
    if (rec == null) return currentGeneration;
    final manifest = SyncManifest.fromJson(await _decryptJson(rec.bytes));
    if (manifest.generation != currentGeneration) return manifest.generation;
    final totalDeltaBytes = manifest.deltas.fold<int>(0, (s, d) => s + d.size);
    if (manifest.deltas.length < compactionDeltaThreshold && totalDeltaBytes < compactionBytesThreshold) {
      return currentGeneration;
    }
    try {
      await _compactManifest(manifest, rec.version);
      return manifest.generation + 1;
    } on SyncException {
      return currentGeneration; // CAS 冲突/并发追加：保留原清单，下次同步再压缩
    }
  }

  Future<void> compactManifestImpl(SyncManifest manifest, String? version) async {
    final now = clock.now().millisecondsSinceEpoch;
    final nextGen = manifest.generation + 1;
    final rowsByTable = await _snapshotBaseRows(now: now, resetRev: true, persist: false);
    final baseFile = 'base-$nextGen-$_deviceId.bin';
    final bytesMap = {'proto': 1, 'generation': nextGen, 'createdAt': now, 'rows': rowsByTable};
    final baseBytes = await _encryptJson(bytesMap);
    await storage.writeObject(baseFile, baseBytes);
    final newManifest = SyncManifest(generation: nextGen, baseFile: baseFile, deltas: [], updatedAt: now);
    final ok = await storage.writeObjectCas(IncrementalSyncEngine.manifestObject, await _encryptJson(newManifest.toJson()), version);
    if (!ok) {
      try {
        await storage.deleteObject(baseFile);
      } catch (_) {}
      throw const SyncException('同步基线压缩冲突，稍后重试');
    }
    final verifyRec = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
    if (verifyRec == null) throw const SyncException('同步基线清单写入失败');
    final verify = SyncManifest.fromJson(await _decryptJson(verifyRec.bytes));
    if (verify.generation != nextGen || verify.baseFile != baseFile) {
      try {
        await storage.deleteObject(baseFile);
      } catch (_) {}
      throw const SyncException('同步基线被并发更新，稍后重试');
    }
    await db.transaction(() async {
      for (final spec in syncTableSpecs) {
        final list = rowsByTable[spec.entity] as List? ?? const [];
        for (final entry in list) {
          final e = (entry as Map).cast<String, dynamic>();
          final it = _itemsByGid[e['gid'] as String];
          if (it == null) continue;
          it.baseJson = jsonEncode(e['row']);
          it.rev = (e['rev'] as num?)?.toInt() ?? 1;
          it.state = 'active';
          it.syncedAt = now;
          await _saveItem(it);
        }
      }
      await db.customStatement("DELETE FROM sync_items WHERE state = 'deleted' AND base_json IS NULL");
    });
    await _setSetting(IncrementalSyncEngine.generationKey, '$nextGen');
    await _setSetting(IncrementalSyncEngine.baseFileKey, baseFile);
    await _writeCursors({});
    final oldFiles = <String>{manifest.baseFile, for (final d in manifest.deltas) d.file}..remove(baseFile);
    for (final f in oldFiles) {
      try {
        await storage.deleteObject(f);
      } catch (_) {}
    }
  }
}
