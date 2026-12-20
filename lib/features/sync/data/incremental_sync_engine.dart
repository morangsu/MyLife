import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../settings/data/backup_crypto.dart';
import '../../settings/data/cloud_object_storage.dart';
import '../domain/sync_models.dart';
import 'sync_table_registry.dart';

class _ColMeta {
  final String name;
  final String type;
  final bool notNull;
  _ColMeta(this.name, this.type, this.notNull);
}

class _TableSchema {
  final SyncTableSpec spec;
  final Map<String, _ColMeta> cols;
  final List<String> fields; // canonical synced columns
  _TableSchema(this.spec, this.cols, this.fields);
}

class _Item {
  String entityType;
  String localKey;
  String gid;
  String? baseJson;
  int rev;
  String state;
  int? syncedAt;
  _Item({required this.entityType, required this.localKey, required this.gid, this.baseJson, this.rev = 0, this.state = 'active', this.syncedAt});
}

class _ItemUpdate {
  final _Item item;
  final String? baseJson;
  final int rev;
  final String state;
  _ItemUpdate(this.item, {required this.baseJson, required this.rev, required this.state});
}

class _LocalDiff {
  final List<SyncOp> ops;
  final List<_ItemUpdate> updates;
  _LocalDiff(this.ops, this.updates);
}

class _UnresolvedReference implements Exception {
  final String message;
  const _UnresolvedReference(this.message);
  @override
  String toString() => message;
}

/// 增量加密同步引擎（Round 41a，纯数据层）：
/// - 远端 `P.d/`：`manifest.bin`（加密清单）、`base-<gen>.bin`（加密基线）、`delta-<gen>-<device>-<seq>.bin`（加密增量）
/// - 本地 `sync_items` 影子记录全局 ID、上次同步规范快照与逻辑版本，用于字段级三方合并与墓碑
/// - 冲突：同字段并发修改按逻辑版本 rev 优先、平局按 deviceId 字典序决胜（不依赖设备时钟）；
///   删除 vs 编辑同样比较 (rev, deviceId)；合并结果会在同一轮再发布使设备收敛。
/// - 所有网络错误在修改本地同步状态前抛出；远端文件使用同步密钥 v3 容器加密。
class IncrementalSyncEngine {
  final AppDatabase db;
  final Clock clock;
  final CloudObjectStorage storage;
  final Uint8List syncKey;
  final String? deviceIdOverride;
  final int compactionDeltaThreshold;
  final int compactionBytesThreshold;
  final AppSettingsService _settings;

  static const String manifestObject = 'manifest.bin';
  static const String deviceIdKey = 'sync.device_id';
  static const String generationKey = 'sync.generation';
  static const String baseFileKey = 'sync.base_file';
  static const String cursorsKey = 'sync.cursors';
  static const String lastSyncAtKey = 'sync.last_sync_at';

  bool _busy = false;
  String _deviceId = '';
  final Map<String, _TableSchema> _schemas = {};
  final Map<String, _Item> _itemsByKey = {};
  final Map<String, _Item> _itemsByGid = {};
  int _conflicts = 0;
  final List<SyncConflict> _conflictDetails = [];
  int _appliedOps = 0;

  IncrementalSyncEngine({
    required this.db,
    required this.clock,
    required this.storage,
    required this.syncKey,
    this.deviceIdOverride,
    this.compactionDeltaThreshold = 200,
    this.compactionBytesThreshold = 4 * 1024 * 1024,
  }) : _settings = AppSettingsService(db, clock);

  Future<SyncReport> sync() async {
    if (_busy) throw const SyncException('同步正在进行中');
    _busy = true;
    try {
      if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
      _deviceId = await _resolveDeviceId();
      _conflicts = 0;
      _conflictDetails.clear();
      _appliedOps = 0;
      await _loadSchemas();
      final manifestRec = await storage.readObjectRecord(manifestObject);
      if (manifestRec == null) return await _bootstrap();
      var manifest = SyncManifest.fromJson(await _decryptJson(manifestRec.bytes));
      final storedGen = await _settings.getInt(generationKey);
      final storedBase = await _settings.get(baseFileKey);
      if (storedGen != manifest.generation || storedBase != manifest.baseFile) {
        await _loadBase(manifest);
        await _setSetting(generationKey, '${manifest.generation}');
        await _setSetting(baseFileKey, manifest.baseFile);
        await _writeCursors({});
      }
      await _ensureSyncItems();
      final cursors = await _readCursors();
      for (final ref in manifest.deltas) {
        if (ref.deviceId == _deviceId) {
          if ((cursors[ref.deviceId] ?? 0) < ref.seq) cursors[ref.deviceId] = ref.seq;
          continue;
        }
        final seen = cursors[ref.deviceId] ?? 0;
        if (ref.seq <= seen) continue;
        final bytes = await storage.readObject(ref.file);
        if (bytes == null) throw SyncException('缺少增量文件 ${ref.file}');
        final delta = SyncDelta.fromJson(await _decryptJson(bytes));
        if (delta.generation != manifest.generation) throw const SyncException('增量文件代次不匹配');
        // 同一设备可能出现多条未处理增量，按 seq 依次应用（manifest 顺序即上传顺序）
        if (delta.ops.isNotEmpty) await _applyRemoteOps(delta.ops);
        cursors[ref.deviceId] = ref.seq;
        await _writeCursors(cursors);
      }
      await _writeCursors(cursors);
      final published = await _publishLocalChanges(manifest, cursors);
      final finalGen = await _maybeCompact(manifest.generation);
      await _setSetting(lastSyncAtKey, '${clock.now().millisecondsSinceEpoch}');
      return SyncReport(
        bootstrapped: false,
        uploadedDelta: published.uploadedDelta,
        appliedOps: _appliedOps,
        uploadedOps: published.uploadedOps,
        conflicts: _conflicts,
        uploadedBytes: published.uploadedBytes,
        generation: finalGen,
        conflictDetails: List.unmodifiable(_conflictDetails),
      );
    } finally {
      _busy = false;
    }
  }

  Future<String> _resolveDeviceId() async {
    final override = deviceIdOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    final saved = await _settings.get(deviceIdKey);
    if (saved != null && saved.trim().isNotEmpty) return saved.trim();
    final id = _newGid();
    await _settings.set(deviceIdKey, id);
    return id;
  }

  static String _newGid() {
    final rnd = Random.secure();
    return List<String>.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _loadSchemas() async {
    if (_schemas.isNotEmpty) return;
    for (final spec in syncTableSpecs) {
      final rows = await db.customSelect('PRAGMA table_info("${spec.entity}")').get();
      if (rows.isEmpty) throw SyncException('数据库缺少同步表：${spec.entity}');
      final cols = <String, _ColMeta>{};
      for (final r in rows) {
        final name = r.data['name'] as String;
        final type = (r.data['type'] as String? ?? '').toUpperCase();
        final notNull = ((r.data['notnull'] as num?)?.toInt() ?? 0) == 1 || ((r.data['pk'] as num?)?.toInt() ?? 0) > 0;
        cols[name] = _ColMeta(name, type, notNull);
      }
      final fields = <String>[];
      for (final name in cols.keys) {
        if (spec.autoId && name == 'id') continue;
        if (spec.localOnlyFields.contains(name)) continue;
        fields.add(name);
      }
      _schemas[spec.entity] = _TableSchema(spec, cols, fields);
    }
  }

  Future<void> _reloadItems() async {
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

  Future<void> _ensureSyncItems() async {
    await _reloadItems();
    for (final spec in syncTableSpecs) {
      final rows = await _loadRawRows(spec.entity);
      for (final raw in rows) {
        final lk = _localKeyFromRaw(spec, raw);
        final key = _k(spec.entity, lk);
        if (_itemsByKey.containsKey(key)) continue;
        final it = _Item(entityType: spec.entity, localKey: lk, gid: _newGid(), baseJson: null, rev: 0, state: 'active');
        await _insertItemRow(it);
        _itemsByKey[key] = it;
        _itemsByGid[it.gid] = it;
      }
    }
  }

  Future<void> _insertItemRow(_Item it) async {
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

  Future<void> _saveItem(_Item it) async {
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(
      gid: Value(it.gid),
      baseJson: Value(it.baseJson),
      rev: Value(it.rev),
      state: Value(it.state),
      syncedAt: Value(it.syncedAt),
    ));
  }

  Future<void> _changeItemGid(_Item it, String newGid) async {
    if (it.gid == newGid) return;
    final oldGid = it.gid;
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(gid: Value(newGid)));
    _itemsByGid.remove(oldGid);
    it.gid = newGid;
    _itemsByGid[newGid] = it;
  }

  Future<void> _changeItemLocalKey(_Item it, String newLocalKey) async {
    if (it.localKey == newLocalKey) return;
    final oldKey = _k(it.entityType, it.localKey);
    await (db.update(db.syncItems)..where((s) => s.entityType.equals(it.entityType) & s.localKey.equals(it.localKey))).write(SyncItemsCompanion(localKey: Value(newLocalKey)));
    _itemsByKey.remove(oldKey);
    it.localKey = newLocalKey;
    _itemsByKey[_k(it.entityType, newLocalKey)] = it;
  }

  Future<List<Map<String, dynamic>>> _loadRawRows(String entity) async {
    final rows = await db.customSelect('SELECT * FROM "$entity"').get();
    return [for (final r in rows) Map<String, dynamic>.from(r.data)];
  }

  dynamic _norm(_TableSchema schema, String field, dynamic v) {
    if (v == null) return null;
    dynamic n = v;
    if (n is bool) n = n ? 1 : 0;
    final type = schema.cols[field]?.type ?? '';
    if (type.contains('REAL') || type.contains('FLOA') || type.contains('DOUB')) {
      if (n is num) return n.toDouble();
      return double.tryParse(n.toString()) ?? n;
    }
    if (type.contains('INT') || type.contains('BOOL')) {
      if (n is num) return n.toInt();
      return int.tryParse(n.toString()) ?? n;
    }
    return n is String ? n : n.toString();
  }

  String _localKeyFromRaw(SyncTableSpec spec, Map<String, dynamic> raw) {
    final schema = _schemas[spec.entity]!;
    if (spec.autoId) return '${(raw['id'] as num).toInt()}';
    return jsonEncode([for (final p in spec.pk) _norm(schema, p, raw[p])]);
  }

  String _localKeyFromLocal(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) {
    if (spec.autoId) return '${local['id']}';
    return jsonEncode([for (final p in spec.pk) local[p]]);
  }

  ({String sql, List<Object> args}) _whereForLocalKey(SyncTableSpec spec, _TableSchema schema, String localKey) {
    if (spec.autoId) return (sql: '"id" = ?', args: [int.parse(localKey)]);
    final vals = jsonDecode(localKey) as List;
    final parts = <String>[];
    final args = <Object>[];
    for (var i = 0; i < spec.pk.length; i++) {
      parts.add('"${spec.pk[i]}" = ?');
      args.add(_norm(schema, spec.pk[i], vals[i]) as Object);
    }
    return (sql: parts.join(' AND '), args: args);
  }

  Future<Map<String, dynamic>?> _loadLocalRow(SyncTableSpec spec, String localKey) async {
    final schema = _schemas[spec.entity]!;
    final where = _whereForLocalKey(spec, schema, localKey);
    final rows = await db.customSelect(
      'SELECT * FROM "${spec.entity}" WHERE ${where.sql} LIMIT 1',
      variables: [for (final a in where.args) Variable<Object>(a)],
    ).get();
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first.data);
  }

  Future<String> _insertLocalRow(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) async {
    final cols = schema.fields;
    final sql = 'INSERT INTO "${spec.entity}" (${cols.map((c) => '"$c"').join(', ')}) VALUES (${List.filled(cols.length, '?').join(', ')})';
    await db.customStatement(sql, [for (final f in cols) local[f]]);
    if (spec.autoId) {
      final r = await db.customSelect('SELECT last_insert_rowid() AS id').getSingle();
      final id = (r.data['id'] as num).toInt();
      return '$id';
    }
    return _localKeyFromLocal(spec, schema, local);
  }

  Future<void> _updateLocalRow(SyncTableSpec spec, _TableSchema schema, String localKey, Map<String, dynamic> local) async {
    final where = _whereForLocalKey(spec, schema, localKey);
    final sets = <String>[];
    final args = <Object?>[];
    for (final f in schema.fields) {
      if (!spec.autoId && spec.pk.contains(f)) continue;
      sets.add('"$f" = ?');
      args.add(local[f]);
    }
    if (sets.isEmpty) return;
    await db.customStatement('UPDATE "${spec.entity}" SET ${sets.join(', ')} WHERE ${where.sql}', [...args, ...where.args]);
  }

  Future<void> _deleteLocalRow(SyncTableSpec spec, _TableSchema schema, String localKey) async {
    final where = _whereForLocalKey(spec, schema, localKey);
    await db.customStatement('DELETE FROM "${spec.entity}" WHERE ${where.sql}', where.args);
  }

  Map<String, dynamic> _canonicalizeRaw(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    for (final f in schema.fields) {
      final v = raw[f];
      if (spec.refs.containsKey(f)) {
        if (v == null) {
          out[f] = null;
        } else if (v is num && v == 0) {
          out[f] = 0;
        } else {
          final target = spec.refs[f]!;
          out[f] = _itemsByKey[_k(target, '$v')]?.gid;
        }
      } else {
        out[f] = _norm(schema, f, v);
      }
    }
    return out;
  }

  Future<Map<String, Map<String, dynamic>>> _buildCanonicalTable(SyncTableSpec spec) async {
    final schema = _schemas[spec.entity]!;
    final rows = await _loadRawRows(spec.entity);
    final out = <String, Map<String, dynamic>>{};
    for (final raw in rows) {
      final lk = _localKeyFromRaw(spec, raw);
      out[lk] = _canonicalizeRaw(spec, schema, raw);
    }
    return out;
  }

  Map<String, dynamic> _normalizeRemoteRow(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    for (final f in schema.fields) {
      final v = row[f];
      out[f] = spec.refs.containsKey(f) ? v : _norm(schema, f, v);
    }
    return out;
  }

  Map<String, dynamic> _toLocalRow(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> canonical) {
    final out = <String, dynamic>{};
    for (final f in schema.fields) {
      final v = canonical[f];
      if (spec.refs.containsKey(f)) {
        if (v == null) {
          out[f] = null;
        } else if (v is num && v == 0) {
          out[f] = 0;
        } else {
          final target = spec.refs[f]!;
          final ti = _itemsByGid[v.toString()];
          final exists = ti != null && ti.state == 'active' && _itemsByKey.containsKey(_k(target, ti.localKey));
          if (!exists) {
            final col = schema.cols[f];
            if (f == 'category_id') {
              out[f] = 0;
            } else if (col != null && !col.notNull) {
              out[f] = null;
            } else {
              throw _UnresolvedReference('缺少引用 ${spec.entity}.$f -> $target:$v');
            }
          } else {
            out[f] = int.tryParse(ti.localKey) ?? ti.localKey;
          }
        }
      } else {
        out[f] = _norm(schema, f, v);
      }
    }
    return out;
  }

  static bool _eq(dynamic a, dynamic b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a is num && b is num) return a == b;
    return a == b;
  }

  String _naturalKey(SyncTableSpec spec, Map<String, dynamic> canonical) {
    final parts = <String>[];
    for (final k in spec.naturalKey) {
      parts.add(jsonEncode(canonical[k]));
    }
    if (spec.keyWithDeletedFlag) {
      parts.add(canonical['deleted_at'] != null ? 'd1' : 'd0');
    }
    return parts.join('|');
  }

  Future<String?> _findNaturalMatch(
    SyncTableSpec spec,
    Map<String, dynamic> remote, {
    bool onlyUnsynced = false,
    bool allowFallback = false,
  }) async {
    if (spec.naturalKey.isEmpty) return null;
    final nk = _naturalKey(spec, remote);
    final local = await _buildCanonicalTable(spec);
    bool eligible(String localKey) {
      if (!onlyUnsynced) return true;
      return _itemsByKey[_k(spec.entity, localKey)]?.baseJson == null;
    }
    for (final e in local.entries) {
      if (!eligible(e.key)) continue;
      if (_naturalKey(spec, e.value) == nk) return e.key;
    }
    if (!allowFallback || spec.fallbackKey.isEmpty) return null;
    String fb(Map<String, dynamic> r) => jsonEncode([for (final k in spec.fallbackKey) r[k]]);
    final targetFb = fb(remote);
    String? found;
    var count = 0;
    for (final e in local.entries) {
      if (!eligible(e.key)) continue;
      if (fb(e.value) == targetFb) {
        found = e.key;
        count++;
      }
    }
    return count == 1 ? found : null;
  }

  Future<void> _applyRemoteOps(List<SyncOp> ops) async {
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

  Future<void> _applyOne(SyncOp op) async {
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
        if (!_eq(localCanon[f], base[f])) {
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
        final existing = _itemsByKey[_k(spec.entity, matchKey)];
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
      _itemsByKey[_k(it.entityType, it.localKey)] = it;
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
      final remoteChanged = op.changed.containsKey(f) || !_eq(rv, bv);
      final localChanged = !_eq(lv, bv);
      dynamic use;
      if (!remoteChanged) {
        use = lv;
      } else if (!localChanged) {
        use = rv;
      } else if (_eq(lv, rv)) {
        use = lv;
      } else {
        _conflicts++;
        final remoteWins = _tupleGreater(op.rev, op.deviceId, localPendingRev, _deviceId);
        conflictedFields.add(f);
        conflictWinner ??= remoteWins ? 'remote' : 'local';
        use = remoteWins ? rv : lv;
      }
      merged[f] = use;
      if (!_eq(use, lv)) differs = true;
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

  Future<_LocalDiff> _computeLocalDiff() async {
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
            if (!_eq(cur[f], null)) changed[f] = {'old': null, 'new': cur[f]};
          }
          final rev = it.rev + 1;
          upserts.add(SyncOp(table: spec.entity, gid: it.gid, op: 'upsert', rev: rev, deviceId: _deviceId, row: cur, changed: changed));
          updates.add(_ItemUpdate(it, baseJson: jsonEncode(cur), rev: rev, state: 'active'));
        } else {
          for (final f in schema.fields) {
            if (!_eq(cur[f], base[f])) changed[f] = {'old': base[f], 'new': cur[f]};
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

  Future<SyncReport> _publishLocalChanges(SyncManifest manifest, Map<String, int> cursors) async {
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

  Future<void> _appendDeltaToManifest(SyncManifest manifest, SyncDeltaRef ref) async {
    for (var attempt = 0; attempt < 6; attempt++) {
      final rec = await storage.readObjectRecord(manifestObject);
      if (rec == null) throw const SyncException('远端同步清单丢失，请重试');
      final latest = SyncManifest.fromJson(await _decryptJson(rec.bytes));
      if (latest.generation != manifest.generation) throw const SyncException('远端已切换到新的同步代次，请重试');
      if (!latest.deltas.any((d) => d.file == ref.file)) {
        latest.deltas.add(ref);
        latest.updatedAt = clock.now().millisecondsSinceEpoch;
        final ok = await storage.writeObjectCas(manifestObject, await _encryptJson(latest.toJson()), rec.version);
        if (!ok) continue;
      }
      final verifyRec = await storage.readObjectRecord(manifestObject);
      if (verifyRec != null) {
        final verify = SyncManifest.fromJson(await _decryptJson(verifyRec.bytes));
        if (verify.deltas.any((d) => d.file == ref.file)) return;
      }
    }
    throw const SyncException('更新远端同步清单冲突，稍后重试');
  }

  Future<int> _maybeCompact(int currentGeneration) async {
    final rec = await storage.readObjectRecord(manifestObject);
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

  Future<void> _compactManifest(SyncManifest manifest, String? version) async {
    final now = clock.now().millisecondsSinceEpoch;
    final nextGen = manifest.generation + 1;
    final rowsByTable = await _snapshotBaseRows(now: now, resetRev: true, persist: false);
    final baseFile = 'base-$nextGen-$_deviceId.bin';
    final bytesMap = {'proto': 1, 'generation': nextGen, 'createdAt': now, 'rows': rowsByTable};
    final baseBytes = await _encryptJson(bytesMap);
    await storage.writeObject(baseFile, baseBytes);
    final newManifest = SyncManifest(generation: nextGen, baseFile: baseFile, deltas: [], updatedAt: now);
    final ok = await storage.writeObjectCas(manifestObject, await _encryptJson(newManifest.toJson()), version);
    if (!ok) {
      try {
        await storage.deleteObject(baseFile);
      } catch (_) {}
      throw const SyncException('同步基线压缩冲突，稍后重试');
    }
    final verifyRec = await storage.readObjectRecord(manifestObject);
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
    await _setSetting(generationKey, '$nextGen');
    await _setSetting(baseFileKey, baseFile);
    await _writeCursors({});
    final oldFiles = <String>{manifest.baseFile, for (final d in manifest.deltas) d.file}..remove(baseFile);
    for (final f in oldFiles) {
      try {
        await storage.deleteObject(f);
      } catch (_) {}
    }
  }

  Future<Map<String, List<Map<String, dynamic>>>> _snapshotBaseRows({required int now, required bool resetRev, bool persist = true}) async {
    final rowsByTable = <String, List<Map<String, dynamic>>>{};
    await db.transaction(() async {
      for (final spec in syncTableSpecs) {
        final canonical = await _buildCanonicalTable(spec);
        final list = <Map<String, dynamic>>[];
        for (final entry in canonical.entries) {
          final it = _itemsByKey[_k(spec.entity, entry.key)];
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

  Future<SyncReport> _bootstrap() async {
    final now = clock.now().millisecondsSinceEpoch;
    await _ensureSyncItems();
    final rowsByTable = await _snapshotBaseRows(now: now, resetRev: false);
    final basePayload = {'proto': 1, 'generation': 1, 'createdAt': now, 'rows': rowsByTable};
    final baseBytes = await _encryptJson(basePayload);
    await storage.writeObject('base-1.bin', baseBytes);
    final manifest = SyncManifest(generation: 1, baseFile: 'base-1.bin', deltas: [], updatedAt: now);
    final existing = await storage.readObjectRecord(manifestObject);
    if (existing != null) throw const SyncException('远端同步已由其他设备初始化，请重试');
    final created = await storage.writeObjectCas(manifestObject, await _encryptJson(manifest.toJson()), null);
    if (!created) throw const SyncException('远端同步已由其他设备初始化，请重试');
    await db.customStatement("DELETE FROM sync_items WHERE state = 'deleted' AND base_json IS NULL");
    await _setSetting(generationKey, '1');
    await _setSetting(baseFileKey, 'base-1.bin');
    await _writeCursors({});
    await _setSetting(lastSyncAtKey, '$now');
    return SyncReport(bootstrapped: true, uploadedBytes: baseBytes.length, generation: 1);
  }

  Future<void> _loadBase(SyncManifest manifest) async {
    final baseBytes = await storage.readObject(manifest.baseFile);
    if (baseBytes == null) throw SyncException('缺少同步基线文件 ${manifest.baseFile}');
    final payload = await _decryptJson(baseBytes);
    await _applyBasePayload(payload, clock.now().millisecondsSinceEpoch);
  }

  bool _sameFields(_TableSchema schema, Map<String, dynamic> a, Map<String, dynamic> b) {
    for (final f in schema.fields) {
      if (!_eq(a[f], b[f])) return false;
    }
    return true;
  }

  Future<void> _applyBasePayload(Map<String, dynamic> payload, int now) async {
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
            final it = _itemsByKey[_k(spec.entity, matchKey)];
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
          _itemsByKey[_k(it.entityType, it.localKey)] = it;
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

  /// 手动“上传完整备份”后重建增量基线：提升 generation，旧增量/旧基线保留但不再引用。
  Future<SyncReport> resetBaseline() async {
    if (_busy) throw const SyncException('同步正在进行中');
    _busy = true;
    try {
      if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
      _deviceId = await _resolveDeviceId();
      await _loadSchemas();
      final now = clock.now().millisecondsSinceEpoch;
      var nextGen = 1;
      final oldRec = await storage.readObjectRecord(manifestObject);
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
      final ok = await storage.writeObjectCas(manifestObject, await _encryptJson(manifest.toJson()), oldRec?.version);
      if (!ok) throw const SyncException('同步基线被并发更新，请重试');
      final verifyRec = await storage.readObjectRecord(manifestObject);
      if (verifyRec == null) throw const SyncException('同步基线清单写入失败');
      final verify = SyncManifest.fromJson(await _decryptJson(verifyRec.bytes));
      if (verify.generation != nextGen || verify.baseFile != baseFile) {
        throw const SyncException('同步基线被并发更新，请重试');
      }
      await db.customStatement("DELETE FROM sync_items WHERE state = 'deleted' AND base_json IS NULL");
      await _setSetting(generationKey, '$nextGen');
      await _setSetting(baseFileKey, baseFile);
      await _writeCursors({});
      await _setSetting(lastSyncAtKey, '$now');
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
  Future<SyncReport> overwriteFromRemote() async {
    if (_busy) throw const SyncException('同步正在进行中');
    _busy = true;
    try {
      if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
      _deviceId = await _resolveDeviceId();
      _conflicts = 0;
      _conflictDetails.clear();
      _appliedOps = 0;
      await _loadSchemas();
      final raw = await storage.readObject(manifestObject);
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
      await _setSetting(generationKey, '${manifest.generation}');
      await _setSetting(baseFileKey, manifest.baseFile);
      await _writeCursors(cursors);
      await _setSetting(lastSyncAtKey, '$now');
      return SyncReport(appliedOps: _appliedOps, conflicts: _conflicts, generation: manifest.generation, conflictDetails: List.unmodifiable(_conflictDetails));
    } finally {
      _busy = false;
    }
  }

  Future<Map<String, int>> _readCursors() async {
    final raw = await _settings.get(cursorsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw);
      if (m is Map) return {for (final e in m.entries) e.key.toString(): (e.value as num).toInt()};
    } catch (_) {}
    return {};
  }

  Future<void> _writeCursors(Map<String, int> cursors) => _settings.set(cursorsKey, jsonEncode(cursors));

  Future<void> _setSetting(String key, String value) => _settings.set(key, value);

  Future<Uint8List> _encryptJson(Object json) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(json)));
    return BackupCrypto.encryptWithKey(plain, syncKey);
  }

  Future<Map<String, dynamic>> _decryptJson(Uint8List bytes) async {
    final clear = await BackupCrypto.decryptWithKey(bytes, syncKey);
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map) throw const SyncException('同步文件格式不正确');
    return decoded.cast<String, dynamic>();
  }
}