part of 'incremental_sync_engine.dart';

/// 增量同步引擎：影子记录持久化（重载/初始化/保存/改 GID/改本地键，从主文件拆出）。
extension IncrementalSyncEngineItems on IncrementalSyncEngine {
  Future<void> reloadItemsImpl() async {
    _itemsByKey.clear();
    _itemsByGid.clear();
    final rows = await db.select(db.syncItems).get();
    for (final r in rows) {
      final it = _Item(
        entityType: r.entityType,
        localKey: r.localKey,
        gid: r.gid,
        baseJson: r.baseJson,
        rev: r.rev,
        state: r.state,
        syncedAt: r.syncedAt,
      );
      _itemsByKey[_k(it.entityType, it.localKey)] = it;
      _itemsByGid[it.gid] = it;
    }
  }

  static String _k(String entity, String localKey) => '$entity\u0000$localKey';

  Future<void> ensureSyncItemsImpl() async {
    await _reloadItems();
    for (final spec in syncTableSpecs) {
      final rows = await _loadRawRows(spec.entity);
      for (final raw in rows) {
        final lk = _localKeyFromRaw(spec, raw);
        final key = _k(spec.entity, lk);
        if (_itemsByKey.containsKey(key)) continue;
        final it = _Item(entityType: spec.entity, localKey: lk, gid: IncrementalSyncEngine._newGid(), baseJson: null, rev: 0, state: 'active');
        await _insertItemRow(it);
        _itemsByKey[key] = it;
        _itemsByGid[it.gid] = it;
      }
    }
  }

  Future<void> insertItemRowImpl(_Item it) async {
    await db.into(db.syncItems).insert(SyncItemsCompanion.insert(
          entityType: it.entityType,
          localKey: it.localKey,
          gid: it.gid,
          baseJson: Value(it.baseJson),
          rev: Value(it.rev),
          state: Value(it.state),
          syncedAt: Value(it.syncedAt),
        ));
  }

  Future<void> saveItemImpl(_Item it) async {
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(
      gid: Value(it.gid),
      baseJson: Value(it.baseJson),
      rev: Value(it.rev),
      state: Value(it.state),
      syncedAt: Value(it.syncedAt),
    ));
  }

  Future<void> changeItemGidImpl(_Item it, String newGid) async {
    if (it.gid == newGid) return;
    final oldGid = it.gid;
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(gid: Value(newGid)));
    _itemsByGid.remove(oldGid);
    it.gid = newGid;
    _itemsByGid[newGid] = it;
  }

  Future<void> changeItemLocalKeyImpl(_Item it, String newLocalKey) async {
    if (it.localKey == newLocalKey) return;
    final oldKey = _k(it.entityType, it.localKey);
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(localKey: Value(newLocalKey)));
    _itemsByKey.remove(oldKey);
    it.localKey = newLocalKey;
    _itemsByKey[_k(it.entityType, newLocalKey)] = it;
  }
}
