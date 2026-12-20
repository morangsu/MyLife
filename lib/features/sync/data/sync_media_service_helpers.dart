part of 'sync_media_service.dart';

/// 同步媒体服务：索引编解码/读取与实体映射/等价判断辅助（从主文件拆出）。
extension SyncMediaHelpers on SyncMediaService {
  Future<Uint8List> encryptIndexImpl(Map<String, dynamic> doc) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
    return BackupCrypto.encryptWithKey(plain, syncKey);
  }

  Future<Map<String, Map<String, dynamic>>> decodeIndexImpl(Uint8List raw) async {
    final clear = await BackupCrypto.decryptWithKey(raw, syncKey);
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map) throw const SyncException('媒体索引格式不正确');
    final out = <String, Map<String, dynamic>>{};
    final entries = decoded['entries'];
    if (entries is List) {
      for (final e in entries) {
        if (e is Map) {
          final m = e.cast<String, dynamic>();
          final k = m['key'];
          if (k is String) out[k] = m;
        }
      }
    }
    return out;
  }

  Future<({Map<String, Map<String, dynamic>> entries, String? version})> readRemoteIndexRecordImpl() async {
    final rec = await storage.readObjectRecord(SyncMediaService.indexObject);
    if (rec == null) return (entries: <String, Map<String, dynamic>>{}, version: null);
    return (entries: await _decodeIndex(rec.bytes), version: rec.version);
  }

  Future<Map<String, Map<String, dynamic>>> readRemoteIndexImpl() async => (await _readRemoteIndexRecord()).entries;

  Future<String?> ownerGidImpl(String ownerType, int ownerId) async {
    final table = ownerType == 'invoice' ? 'invoices' : ownerType == 'insurance' ? 'insurances' : null;
    if (table == null) return null;
    final exists = await db.customSelect('SELECT transaction_id FROM "$table" WHERE transaction_id = ? LIMIT 1', variables: [Variable<Object>(ownerId)]).get();
    if (exists.isEmpty) return null;
    final rows = await (db.select(db.syncItems)..where((s) => s.entityType.equals('transactions') & s.localKey.equals('$ownerId'))).get();
    if (rows.isEmpty) return null;
    return rows.first.gid;
  }

  Future<int?> ownerLocalIdImpl(String ownerType, String ownerGid) async {
    final rows = await (db.select(db.syncItems)..where((s) => s.gid.equals(ownerGid))).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    if (r.entityType != 'transactions') return null;
    final id = int.tryParse(r.localKey);
    if (id == null) return null;
    final table = ownerType == 'invoice' ? 'invoices' : ownerType == 'insurance' ? 'insurances' : null;
    if (table == null) return null;
    final ex = await db.customSelect('SELECT transaction_id FROM "$table" WHERE transaction_id = ? LIMIT 1', variables: [Variable<Object>(id)]).get();
    return ex.isEmpty ? null : id;
  }

  bool sameActiveImpl(Map<String, dynamic> a, Map<String, dynamic> b) {
    return a['deletedAt'] == null &&
        b['deletedAt'] == null &&
        a['ownerType'] == b['ownerType'] &&
        a['ownerGid'] == b['ownerGid'] &&
        a['sha256'] == b['sha256'] &&
        a['fileName'] == b['fileName'] &&
        a['mime'] == b['mime'] &&
        ((a['sizeBytes'] as num?)?.toInt() ?? 0) == ((b['sizeBytes'] as num?)?.toInt() ?? 0);
  }

  bool equivalentImpl(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a['deletedAt'] != null || b['deletedAt'] != null) {
      return a['deletedAt'] != null && b['deletedAt'] != null;
    }
    return _sameActive(a, b);
  }
}
