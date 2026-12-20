/// 增量同步协议模型（Round 41）。所有对象经同步密钥 v3 容器（HKDF-SHA256 + AES-256-GCM）加密。
class SyncException implements Exception {
  final String message;
  const SyncException(this.message);
  @override
  String toString() => message;
}

class SyncDeltaRef {
  final String file;
  final String deviceId;
  final int seq;
  final int size;
  final int createdAt;
  const SyncDeltaRef({required this.file, required this.deviceId, required this.seq, required this.size, required this.createdAt});
  Map<String, dynamic> toJson() => {'file': file, 'deviceId': deviceId, 'seq': seq, 'size': size, 'createdAt': createdAt};
  factory SyncDeltaRef.fromJson(Map<String, dynamic> m) => SyncDeltaRef(
        file: m['file'] as String,
        deviceId: m['deviceId'] as String,
        seq: m['seq'] as int,
        size: (m['size'] as num).toInt(),
        createdAt: (m['createdAt'] as num).toInt(),
      );
}

class SyncManifest {
  static const int proto = 1;
  int generation;
  String baseFile;
  final List<SyncDeltaRef> deltas;
  int updatedAt;
  SyncManifest({this.generation = 1, this.baseFile = 'base-1.bin', List<SyncDeltaRef>? deltas, this.updatedAt = 0}) : deltas = deltas ?? [];

  Map<String, dynamic> toJson() => {
        'proto': proto,
        'generation': generation,
        'baseFile': baseFile,
        'deltas': [for (final d in deltas) d.toJson()],
        'updatedAt': updatedAt,
      };

  factory SyncManifest.fromJson(Map<String, dynamic> m) {
    if (m['proto'] != proto) throw const SyncException('不支持的同步协议版本');
    return SyncManifest(
      generation: (m['generation'] as num?)?.toInt() ?? 1,
      baseFile: (m['baseFile'] as String?) ?? 'base-1.bin',
      deltas: [for (final e in (m['deltas'] as List? ?? const [])) SyncDeltaRef.fromJson((e as Map).cast<String, dynamic>())],
      updatedAt: (m['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class SyncOp {
  final String table;
  final String gid;
  final String op; // upsert | delete
  final int rev;
  final String deviceId;
  final Map<String, dynamic>? row; // canonical row (refs as gid)
  final Map<String, dynamic> changed; // field -> {'old':..., 'new':...}
  const SyncOp({required this.table, required this.gid, required this.op, required this.rev, required this.deviceId, this.row, this.changed = const {}});

  Map<String, dynamic> toJson() => {
        'table': table,
        'gid': gid,
        'op': op,
        'rev': rev,
        'deviceId': deviceId,
        if (row != null) 'row': row,
        'changed': changed,
      };

  factory SyncOp.fromJson(Map<String, dynamic> m) => SyncOp(
        table: m['table'] as String,
        gid: m['gid'] as String,
        op: m['op'] as String,
        rev: (m['rev'] as num).toInt(),
        deviceId: m['deviceId'] as String,
        row: m['row'] == null ? null : (m['row'] as Map).cast<String, dynamic>(),
        changed: m['changed'] == null ? const {} : (m['changed'] as Map).cast<String, dynamic>(),
      );
}

class SyncDelta {
  static const int proto = 1;
  final int generation;
  final String deviceId;
  final int seq;
  final int createdAt;
  final List<SyncOp> ops;
  const SyncDelta({required this.generation, required this.deviceId, required this.seq, required this.createdAt, required this.ops});

  Map<String, dynamic> toJson() => {
        'proto': proto,
        'generation': generation,
        'deviceId': deviceId,
        'seq': seq,
        'createdAt': createdAt,
        'ops': [for (final o in ops) o.toJson()],
      };

  factory SyncDelta.fromJson(Map<String, dynamic> m) {
    if (m['proto'] != proto) throw const SyncException('不支持的增量协议版本');
    return SyncDelta(
      generation: (m['generation'] as num).toInt(),
      deviceId: m['deviceId'] as String,
      seq: (m['seq'] as num).toInt(),
      createdAt: (m['createdAt'] as num).toInt(),
      ops: [for (final e in (m['ops'] as List? ?? const [])) SyncOp.fromJson((e as Map).cast<String, dynamic>())],
    );
  }
}

/// 单条同步冲突摘要（不包含业务字段值，只记录标识/字段名/胜出方/版本）。
class SyncConflict {
  final String table;
  final String? localKey;
  final String? gid;
  final List<String> fields;
  final String winner; // local | remote
  final String kind; // field | delete_vs_edit
  final int localRev;
  final int remoteRev;
  final String remoteDeviceId;
  final int occurredAt;
  const SyncConflict({
    required this.table,
    this.localKey,
    this.gid,
    this.fields = const [],
    required this.winner,
    required this.kind,
    required this.localRev,
    required this.remoteRev,
    required this.remoteDeviceId,
    required this.occurredAt,
  });

  Map<String, dynamic> toJson() => {
        'table': table,
        if (localKey != null) 'localKey': localKey,
        if (gid != null) 'gid': gid,
        'fields': fields,
        'winner': winner,
        'kind': kind,
        'localRev': localRev,
        'remoteRev': remoteRev,
        'remoteDeviceId': remoteDeviceId,
        'occurredAt': occurredAt,
      };

  factory SyncConflict.fromJson(Map<String, dynamic> m) => SyncConflict(
        table: m['table']?.toString() ?? '',
        localKey: m['localKey']?.toString(),
        gid: m['gid']?.toString(),
        fields: [for (final f in (m['fields'] as List? ?? const [])) f.toString()],
        winner: m['winner']?.toString() ?? 'remote',
        kind: m['kind']?.toString() ?? 'field',
        localRev: (m['localRev'] as num?)?.toInt() ?? 0,
        remoteRev: (m['remoteRev'] as num?)?.toInt() ?? 0,
        remoteDeviceId: m['remoteDeviceId']?.toString() ?? '',
        occurredAt: (m['occurredAt'] as num?)?.toInt() ?? 0,
      );
}

class SyncReport {
  final bool bootstrapped;
  final bool uploadedDelta;
  final int appliedOps;
  final int uploadedOps;
  final int conflicts;
  final int uploadedBytes;
  final int generation;
  final List<SyncConflict> conflictDetails;
  const SyncReport({
    this.bootstrapped = false,
    this.uploadedDelta = false,
    this.appliedOps = 0,
    this.uploadedOps = 0,
    this.conflicts = 0,
    this.uploadedBytes = 0,
    this.generation = 1,
    this.conflictDetails = const [],
  });
}