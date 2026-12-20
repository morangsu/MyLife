part of 'incremental_sync_engine.dart';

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

