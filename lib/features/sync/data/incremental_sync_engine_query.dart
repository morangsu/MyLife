part of 'incremental_sync_engine.dart';

/// 增量同步引擎：规范化/远端行归一/本地行映射/自然键查找阶段（从主文件拆出）。
extension IncrementalSyncEngineQuery on IncrementalSyncEngine {
  Map<String, dynamic> canonicalizeRawImpl(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> raw) {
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
          out[f] = _itemsByKey[IncrementalSyncEngine._k(target, '$v')]?.gid;
        }
      } else {
        out[f] = _norm(schema, f, v);
      }
    }
    return out;
  }

  Future<Map<String, Map<String, dynamic>>> buildCanonicalTableImpl(SyncTableSpec spec) async {
    final schema = _schemas[spec.entity]!;
    final rows = await _loadRawRows(spec.entity);
    final out = <String, Map<String, dynamic>>{};
    for (final raw in rows) {
      final lk = _localKeyFromRaw(spec, raw);
      out[lk] = _canonicalizeRaw(spec, schema, raw);
    }
    return out;
  }

  Map<String, dynamic> normalizeRemoteRowImpl(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    for (final f in schema.fields) {
      final v = row[f];
      out[f] = spec.refs.containsKey(f) ? v : _norm(schema, f, v);
    }
    return out;
  }

  Map<String, dynamic> toLocalRowImpl(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> canonical) {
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
          final exists = ti != null && ti.state == 'active' && _itemsByKey.containsKey(IncrementalSyncEngine._k(target, ti.localKey));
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

  String naturalKeyImpl(SyncTableSpec spec, Map<String, dynamic> canonical) {
    final parts = <String>[];
    for (final k in spec.naturalKey) {
      parts.add(jsonEncode(canonical[k]));
    }
    if (spec.keyWithDeletedFlag) {
      parts.add(canonical['deleted_at'] != null ? 'd1' : 'd0');
    }
    return parts.join('|');
  }

  Future<String?> findNaturalMatchImpl(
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
      return _itemsByKey[IncrementalSyncEngine._k(spec.entity, localKey)]?.baseJson == null;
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
}
