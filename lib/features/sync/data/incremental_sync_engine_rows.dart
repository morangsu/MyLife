part of 'incremental_sync_engine.dart';

/// 增量同步引擎：表结构加载与本地行读写/规范化阶段（从主文件拆出）。
extension IncrementalSyncEngineRows on IncrementalSyncEngine {
  Future<void> loadSchemasImpl() async {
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

  Future<List<Map<String, dynamic>>> loadRawRowsImpl(String entity) async {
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

  String localKeyFromRawImpl(SyncTableSpec spec, Map<String, dynamic> raw) {
    final schema = _schemas[spec.entity]!;
    if (spec.autoId) return '${(raw['id'] as num).toInt()}';
    return jsonEncode([for (final p in spec.pk) _norm(schema, p, raw[p])]);
  }

  String localKeyFromLocalImpl(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) {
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

  Future<Map<String, dynamic>?> loadLocalRowImpl(SyncTableSpec spec, String localKey) async {
    final schema = _schemas[spec.entity]!;
    final where = _whereForLocalKey(spec, schema, localKey);
    final rows = await db.customSelect(
      'SELECT * FROM "${spec.entity}" WHERE ${where.sql} LIMIT 1',
      variables: [for (final a in where.args) Variable<Object>(a)],
    ).get();
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first.data);
  }

  Future<String> insertLocalRowImpl(SyncTableSpec spec, _TableSchema schema, Map<String, dynamic> local) async {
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

  Future<void> updateLocalRowImpl(SyncTableSpec spec, _TableSchema schema, String localKey, Map<String, dynamic> local) async {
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

  Future<void> deleteLocalRowImpl(SyncTableSpec spec, _TableSchema schema, String localKey) async {
    final where = _whereForLocalKey(spec, schema, localKey);
    await db.customStatement('DELETE FROM "${spec.entity}" WHERE ${where.sql}', where.args);
  }
}
