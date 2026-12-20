part of 'incremental_sync_engine.dart';

/// 增量同步引擎：基线快照/bootstrap/加载与应用阶段（从主文件拆出）。
extension IncrementalSyncEngineBase on IncrementalSyncEngine {
  Future<Map<String, List<Map<String, dynamic>>>> snapshotBaseRowsImpl({required int now, required bool resetRev, bool persist = true}) async {
    final rowsByTable = <String, List<Map<String, dynamic>>>{};
    await db.transaction(() async {
      for (final spec in syncTableSpecs) {
        final canonical = await _buildCanonicalTable(spec);
        final list = <Map<String, dynamic>>[];
        for (final entry in canonical.entries) {
          final it = _itemsByKey[IncrementalSyncEngine._k(spec.entity, entry.key)];
          if (it == null) continue;
          final rev = resetRev ? 1 : max(it.rev, 1);
          list.add({'gid': it.gid, 'rev': rev, 'row': entry.value});
          if (persist) {
            it.baseJson = jsonEncode(entry.value);
            it.rev = rev;
            it.state = 'active';
            it.syncedAt = now;
            await _saveItem(it);
          }
        }
        rowsByTable[spec.entity] = list;
      }
    });
    return rowsByTable;
  }

  Future<SyncReport> bootstrapImpl() async {
    final now = clock.now().millisecondsSinceEpoch;
    await _ensureSyncItems();
    final rowsByTable = await _snapshotBaseRows(now: now, resetRev: false);
    final basePayload = {'proto': 1, 'generation': 1, 'createdAt': now, 'rows': rowsByTable};
    final baseBytes = await _encryptJson(basePayload);
    await storage.writeObject('base-1.bin', baseBytes);
    final manifest = SyncManifest(generation: 1, baseFile: 'base-1.bin', deltas: [], updatedAt: now);
    final existing = await storage.readObjectRecord(IncrementalSyncEngine.manifestObject);
    if (existing != null) throw const SyncException('远端同步已由其他设备初始化，请重试');
    final created = await storage.writeObjectCas(IncrementalSyncEngine.manifestObject, await _encryptJson(manifest.toJson()), null);
    if (!created) throw const SyncException('远端同步已由其他设备初始化，请重试');
    await db.customStatement("DELETE FROM sync_items WHERE state = 'deleted' AND base_json IS NULL");
    await _setSetting(IncrementalSyncEngine.generationKey, '1');
    await _setSetting(IncrementalSyncEngine.baseFileKey, 'base-1.bin');
    await _writeCursors({});
    await _setSetting(IncrementalSyncEngine.lastSyncAtKey, '$now');
    return SyncReport(bootstrapped: true, uploadedBytes: baseBytes.length, generation: 1);
  }

  Future<void> loadBaseImpl(SyncManifest manifest) async {
    final baseBytes = await storage.readObject(manifest.baseFile);
    if (baseBytes == null) throw SyncException('缺少同步基线文件 ${manifest.baseFile}');
    final payload = await _decryptJson(baseBytes);
    await _applyBasePayload(payload, clock.now().millisecondsSinceEpoch);
  }

  bool sameFieldsImpl(_TableSchema schema, Map<String, dynamic> a, Map<String, dynamic> b) {
    for (final f in schema.fields) {
      if (!IncrementalSyncEngine._eq(a[f], b[f])) return false;
    }
    return true;
  }

  Future<void> applyBasePayloadImpl(Map<String, dynamic> payload, int now) async {
    if (payload['proto'] != 1) throw const SyncException('不支持的同步基线格式');
    final rowsMap = (payload['rows'] as Map).cast<String, dynamic>();
    await db.transaction(() async {
      await db.customStatement('PRAGMA defer_foreign_keys = ON');
      await _ensureSyncItems();
      for (final spec in syncTableSpecs) {
        final schema = _schemas[spec.entity]!;
        final list = (rowsMap[spec.entity] as List? ?? const []);
        final seenGids = <String>{};
        for (final entry in list) {
          final e = (entry as Map).cast<String, dynamic>();
          final gid = e['gid'] as String;
          final rev = (e['rev'] as num?)?.toInt() ?? 1;
          final remote = _normalizeRemoteRow(spec, schema, (e['row'] as Map).cast<String, dynamic>());
          final existing = _itemsByGid[gid];
          if (existing != null) {
            seenGids.add(gid);
            final oldBase = existing.baseJson == null ? null : (jsonDecode(existing.baseJson!) as Map).cast<String, dynamic>();
            final localRaw = await _loadLocalRow(spec, existing.localKey);
            if (localRaw == null) {
              if (existing.state == 'active' && oldBase != null) {
                // 本地待发布删除：保留删除意图，新基线作为比较基准，下一轮重新发布删除
                existing.baseJson = jsonEncode(remote);
                existing.rev = max(existing.rev, rev);
                existing.state = 'active';
                existing.syncedAt = now;
                await _saveItem(existing);
                continue;
              }
              final local = _toLocalRow(spec, schema, remote);
              final newKey = await _insertLocalRow(spec, schema, local);
              if (newKey != existing.localKey) await _changeItemLocalKey(existing, newKey);
              existing.baseJson = jsonEncode(remote);
              existing.rev = max(existing.rev, rev);
              existing.state = 'active';
              existing.syncedAt = now;
              await _saveItem(existing);
              continue;
            }
            final localCanon = _canonicalizeRaw(spec, schema, localRaw);
            final dirty = oldBase == null || !_sameFields(schema, localCanon, oldBase);
            if (!dirty) {
              final local = _toLocalRow(spec, schema, remote);
              await _updateLocalRow(spec, schema, existing.localKey, local);
            }
            existing.baseJson = jsonEncode(remote);
            existing.rev = max(existing.rev, rev);
            existing.state = 'active';
            existing.syncedAt = now;
            await _saveItem(existing);
            continue;
          }
          final matchKey = await _findNaturalMatch(spec, remote, onlyUnsynced: true, allowFallback: true);
          if (matchKey != null) {
            final it = _itemsByKey[IncrementalSyncEngine._k(spec.entity, matchKey)];
            if (it != null) {
              seenGids.add(gid);
              if (it.gid != gid) await _changeItemGid(it, gid);
              final oldBase = it.baseJson == null ? null : (jsonDecode(it.baseJson!) as Map).cast<String, dynamic>();
              final localRaw = await _loadLocalRow(spec, it.localKey);
              if (localRaw != null) {
                final localCanon = _canonicalizeRaw(spec, schema, localRaw);
                final dirty = oldBase == null || !_sameFields(schema, localCanon, oldBase);
                if (!dirty) {
                  final local = _toLocalRow(spec, schema, remote);
                  await _updateLocalRow(spec, schema, it.localKey, local);
                }
              }
              it.baseJson = jsonEncode(remote);
              it.rev = max(it.rev, rev);
              it.state = 'active';
              it.syncedAt = now;
              await _saveItem(it);
              continue;
            }
          }
          seenGids.add(gid);
          final local = _toLocalRow(spec, schema, remote);
          final newKey = await _insertLocalRow(spec, schema, local);
          final it = _Item(entityType: spec.entity, localKey: newKey, gid: gid, baseJson: jsonEncode(remote), rev: rev, state: 'active', syncedAt: now);
          await _insertItemRow(it);
          _itemsByKey[IncrementalSyncEngine._k(it.entityType, it.localKey)] = it;
          _itemsByGid[it.gid] = it;
        }
        // 旧代次存在、但新基线缺失的行：本地未改动则删除；本地有未同步改动/新行则保留为待发布
        final items = _itemsByKey.values.where((it) => it.entityType == spec.entity).toList();
        for (final it in items) {
          if (seenGids.contains(it.gid)) continue;
          final oldBase = it.baseJson == null ? null : (jsonDecode(it.baseJson!) as Map).cast<String, dynamic>();
          if (it.state != 'active' && oldBase == null) continue;
          final localRaw = await _loadLocalRow(spec, it.localKey);
          if (localRaw == null) {
            if (oldBase != null) {
              it.state = 'deleted';
              it.baseJson = null;
              it.rev = max(it.rev, 1);
              it.syncedAt = now;
              await _saveItem(it);
            }
            continue;
          }
          final localCanon = _canonicalizeRaw(spec, schema, localRaw);
          final dirty = oldBase == null || !_sameFields(schema, localCanon, oldBase);
          if (!dirty) {
            await _deleteLocalRow(spec, schema, it.localKey);
            it.state = 'deleted';
            it.baseJson = null;
            it.rev = max(it.rev, 1);
            it.syncedAt = now;
            await _saveItem(it);
          } else {
            it.baseJson = null;
            it.state = 'active';
            it.rev = max(it.rev, 1);
            it.syncedAt = now;
            await _saveItem(it);
          }
        }
      }
    });
  }
}
