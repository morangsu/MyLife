part of 'incremental_sync_engine.dart';

/// 增量同步引擎：远端增量应用阶段（从主文件拆出）。
extension IncrementalSyncEngineApply on IncrementalSyncEngine {
  Future<void> applyRemoteOpsImpl(List<SyncOp> ops) async {
    await db.transaction(() async {
      await db.customStatement('PRAGMA defer_foreign_keys = ON');
      var pending = List<SyncOp>.from(ops);
      var pass = 0;
      while (pending.isNotEmpty) {
        final failed = <SyncOp>[];
        for (final op in pending) {
          try {
            await _applyOne(op);
            _appliedOps++;
          } on _UnresolvedReference {
            failed.add(op);
          }
        }
        if (failed.length == pending.length) {
          throw const SyncException('同步引用的目标缺失，无法应用增量');
        }
        pending = failed;
        if (++pass > 100) throw const SyncException('同步引用解析失败');
      }
    });
  }

  Future<void> applyOneImpl(SyncOp op) async {
    final spec = syncTableByEntity(op.table);
    if (spec == null) throw SyncException('未知同步表：${op.table}');
    final schema = _schemas[spec.entity]!;
    final now = clock.now().millisecondsSinceEpoch;
    if (op.op == 'delete') {
      final item = _itemsByGid[op.gid];
      if (item == null) return;
      final localRaw = await _loadLocalRow(spec, item.localKey);
      if (localRaw == null) {
        item.state = 'deleted';
        item.baseJson = null;
        item.rev = max(item.rev, op.rev);
        item.syncedAt = now;
        await _saveItem(item);
        return;
      }
      final localCanon = _canonicalizeRaw(spec, schema, localRaw);
      final base = item.baseJson == null ? <String, dynamic>{} : (jsonDecode(item.baseJson!) as Map).cast<String, dynamic>();
      var localChanged = false;
      final changedFields = <String>[];
      for (final f in schema.fields) {
        if (!IncrementalSyncEngine._eq(localCanon[f], base[f])) {
          localChanged = true;
          changedFields.add(f);
        }
      }
      if (localChanged) {
        final localPendingRev = item.rev + 1;
        final remoteWins = _tupleGreater(op.rev, op.deviceId, localPendingRev, _deviceId);
        _conflicts++;
        _conflictDetails.add(SyncConflict(
          table: spec.entity,
          localKey: item.localKey,
          gid: item.gid,
          fields: changedFields,
          winner: remoteWins ? 'remote' : 'local',
          kind: 'delete_vs_edit',
          localRev: localPendingRev,
          remoteRev: op.rev,
          remoteDeviceId: op.deviceId,
          occurredAt: now,
        ));
        if (!remoteWins) {
          item.state = 'active';
          item.baseJson = null;
          item.rev = max(item.rev, op.rev);
          item.syncedAt = now;
          await _saveItem(item);
          return;
        }
      }
      await _deleteLocalRow(spec, schema, item.localKey);
      item.state = 'deleted';
      item.baseJson = null;
      item.rev = max(item.rev, op.rev);
      item.syncedAt = now;
      await _saveItem(item);
      return;
    }
    if (op.op != 'upsert') throw SyncException('未知同步操作：${op.op}');
    final rawRemote = op.row;
    if (rawRemote == null) throw const SyncException('增量缺少行数据');
    final remote = _normalizeRemoteRow(spec, schema, rawRemote);
    var forcePublish = false;
    var item = _itemsByGid[op.gid];
    if (item == null) {
      final matchKey = await _findNaturalMatch(spec, remote);
      if (matchKey != null) {
        final existing = _itemsByKey[IncrementalSyncEngine._k(spec.entity, matchKey)];
        if (existing != null) {
          item = existing;
          if (existing.gid != op.gid) {
            final winner = existing.gid.compareTo(op.gid) <= 0 ? existing.gid : op.gid;
            if (winner != existing.gid && !_itemsByGid.containsKey(winner)) {
              await _changeItemGid(existing, winner);
            } else if (winner == existing.gid) {
              // 本地 gid 胜出：需要把合并结果以本地 gid 再发布，告知对端采用同一 gid
              forcePublish = true;
            }
          }
        }
      }
    }
    if (item == null) {
      final local = _toLocalRow(spec, schema, remote);
      final newKey = await _insertLocalRow(spec, schema, local);
      final it = _Item(entityType: spec.entity, localKey: newKey, gid: op.gid, baseJson: jsonEncode(remote), rev: op.rev, state: 'active', syncedAt: now);
      await _insertItemRow(it);
      _itemsByKey[IncrementalSyncEngine._k(it.entityType, it.localKey)] = it;
      _itemsByGid[it.gid] = it;
      return;
    }
    final localRaw = await _loadLocalRow(spec, item.localKey);
    if (localRaw == null) {
      final local = _toLocalRow(spec, schema, remote);
      final newKey = await _insertLocalRow(spec, schema, local);
      if (newKey != item.localKey) await _changeItemLocalKey(item, newKey);
      item.baseJson = jsonEncode(remote);
      item.rev = max(item.rev, op.rev);
      item.state = 'active';
      item.syncedAt = now;
      await _saveItem(item);
      return;
    }
    final localCanon = _canonicalizeRaw(spec, schema, localRaw);
    final base = item.baseJson == null ? <String, dynamic>{} : (jsonDecode(item.baseJson!) as Map).cast<String, dynamic>();
    final localPendingRev = item.rev + 1;
    final merged = <String, dynamic>{};
    var differs = false;
    final conflictedFields = <String>[];
    String? conflictWinner;
    for (final f in schema.fields) {
      final rv = remote[f];
      final lv = localCanon[f];
      final bv = base[f];
      final remoteChanged = op.changed.containsKey(f) || !IncrementalSyncEngine._eq(rv, bv);
      final localChanged = !IncrementalSyncEngine._eq(lv, bv);
      dynamic use;
      if (!remoteChanged) {
        use = lv;
      } else if (!localChanged) {
        use = rv;
      } else if (IncrementalSyncEngine._eq(lv, rv)) {
        use = lv;
      } else {
        _conflicts++;
        final remoteWins = _tupleGreater(op.rev, op.deviceId, localPendingRev, _deviceId);
        conflictedFields.add(f);
        conflictWinner ??= remoteWins ? 'remote' : 'local';
        use = remoteWins ? rv : lv;
      }
      merged[f] = use;
      if (!IncrementalSyncEngine._eq(use, lv)) differs = true;
    }
    if (conflictedFields.isNotEmpty) {
      _conflictDetails.add(SyncConflict(
        table: spec.entity,
        localKey: item.localKey,
        gid: item.gid,
        fields: conflictedFields,
        winner: conflictWinner ?? 'remote',
        kind: 'field',
        localRev: localPendingRev,
        remoteRev: op.rev,
        remoteDeviceId: op.deviceId,
        occurredAt: now,
      ));
    }
    if (differs) {
      final local = _toLocalRow(spec, schema, merged);
      await _updateLocalRow(spec, schema, item.localKey, local);
    }
    item.baseJson = forcePublish ? null : jsonEncode(remote);
    item.rev = max(item.rev, op.rev);
    item.state = 'active';
    item.syncedAt = now;
    await _saveItem(item);
  }

  static bool _tupleGreater(int revA, String devA, int revB, String devB) {
    if (revA != revB) return revA > revB;
    return devA.compareTo(devB) > 0;
  }
}
