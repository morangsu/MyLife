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

part 'incremental_sync_engine_models.dart';
part 'incremental_sync_engine_ops.dart';
part 'incremental_sync_engine_items.dart';
part 'incremental_sync_engine_base.dart';
part 'incremental_sync_engine_apply.dart';
part 'incremental_sync_engine_publish.dart';
part 'incremental_sync_engine_rows.dart';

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

  static String _k(String entity, String localKey) => IncrementalSyncEngineItems._k(entity, localKey);

  Future<void> _reloadItems() => IncrementalSyncEngineItems(this).reloadItemsImpl();
  Future<void> _ensureSyncItems() => IncrementalSyncEngineItems(this).ensureSyncItemsImpl();
  Future<void> _insertItemRow(_Item it) => IncrementalSyncEngineItems(this).insertItemRowImpl(it);
  Future<void> _saveItem(_Item it) => IncrementalSyncEngineItems(this).saveItemImpl(it);
  Future<void> _changeItemGid(_Item it, String newGid) => IncrementalSyncEngineItems(this).changeItemGidImpl(it, newGid);
  Future<void> _changeItemLocalKey(_Item it, String newLocalKey) => IncrementalSyncEngineItems(this).changeItemLocalKeyImpl(it, newLocalKey);

  Future<void> _loadSchemas() => IncrementalSyncEngineRows(this).loadSchemasImpl();
  Future<List<Map<String, dynamic>>> _loadRawRows(String entity) => IncrementalSyncEngineRows(this).loadRawRowsImpl(entity);
  String _localKeyFromRaw(SyncTableSpec spec, Map<String, dynamic> raw) => IncrementalSyncEngineRows(this).localKeyFromRawImpl(spec, raw);
  String _localKeyFromLocal(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) => IncrementalSyncEngineRows(this).localKeyFromLocalImpl(spec, schema, local);
  Future<Map<String, dynamic>?> _loadLocalRow(SyncTableSpec spec, String localKey) => IncrementalSyncEngineRows(this).loadLocalRowImpl(spec, localKey);
  Future<String> _insertLocalRow(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) => IncrementalSyncEngineRows(this).insertLocalRowImpl(spec, schema, local);
  Future<void> _updateLocalRow(SyncTableSpec spec, _TableSchema schema, String localKey, Map<String, dynamic> local) => IncrementalSyncEngineRows(this).updateLocalRowImpl(spec, schema, localKey, local);
  Future<void> _deleteLocalRow(SyncTableSpec spec, _TableSchema schema, String localKey) => IncrementalSyncEngineRows(this).deleteLocalRowImpl(spec, schema, localKey);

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

  Future<void> _applyRemoteOps(List<SyncOp> ops) => IncrementalSyncEngineApply(this).applyRemoteOpsImpl(ops);
  Future<void> _applyOne(SyncOp op) => IncrementalSyncEngineApply(this).applyOneImpl(op);

  Future<_LocalDiff> _computeLocalDiff() => IncrementalSyncEnginePublish(this).computeLocalDiffImpl();
  Future<SyncReport> _publishLocalChanges(SyncManifest manifest, Map<String, int> cursors) => IncrementalSyncEnginePublish(this).publishLocalChangesImpl(manifest, cursors);
  Future<void> _appendDeltaToManifest(SyncManifest manifest, SyncDeltaRef ref) => IncrementalSyncEnginePublish(this).appendDeltaToManifestImpl(manifest, ref);
  Future<int> _maybeCompact(int currentGeneration) => IncrementalSyncEnginePublish(this).maybeCompactImpl(currentGeneration);
  Future<void> _compactManifest(SyncManifest manifest, String? version) => IncrementalSyncEnginePublish(this).compactManifestImpl(manifest, version);

  Future<Map<String, List<Map<String, dynamic>>>> _snapshotBaseRows({required int now, required bool resetRev, bool persist = true}) => IncrementalSyncEngineBase(this).snapshotBaseRowsImpl(now: now, resetRev: resetRev, persist: persist);
  Future<SyncReport> _bootstrap() => IncrementalSyncEngineBase(this).bootstrapImpl();
  Future<void> _loadBase(SyncManifest manifest) => IncrementalSyncEngineBase(this).loadBaseImpl(manifest);
  bool _sameFields(_TableSchema schema, Map<String, dynamic> a, Map<String, dynamic> b) => IncrementalSyncEngineBase(this).sameFieldsImpl(schema, a, b);
  Future<void> _applyBasePayload(Map<String, dynamic> payload, int now) => IncrementalSyncEngineBase(this).applyBasePayloadImpl(payload, now);

  Future<SyncReport> resetBaseline() => IncrementalSyncEngineOps(this).resetBaselineImpl();
  Future<SyncReport> overwriteFromRemote() => IncrementalSyncEngineOps(this).overwriteFromRemoteImpl();
  Future<Map<String, int>> _readCursors() => IncrementalSyncEngineOps(this).readCursorsImpl();
  Future<void> _writeCursors(Map<String, int> cursors) => IncrementalSyncEngineOps(this).writeCursorsImpl(cursors);
  Future<void> _setSetting(String key, String value) => IncrementalSyncEngineOps(this).setSettingImpl(key, value);
  Future<Uint8List> _encryptJson(Object json) => IncrementalSyncEngineOps(this).encryptJsonImpl(json);
  Future<Map<String, dynamic>> _decryptJson(Uint8List bytes) => IncrementalSyncEngineOps(this).decryptJsonImpl(bytes);
}
