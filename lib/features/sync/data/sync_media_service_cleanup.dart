part of 'sync_media_service.dart';

/// 同步媒体服务：过期墓碑清理与附件下载（从主文件拆出）。
extension SyncMediaCleanup on SyncMediaService {
  bool isExpiredTombstoneImpl(Map<String, dynamic> e, int now) {
    final deletedAt = (e['deletedAt'] as num?)?.toInt();
    if (deletedAt == null) return false;
    final age = now - deletedAt;
    if (tombstoneRetention <= Duration.zero) return age >= 0;
    return age > tombstoneRetention.inMilliseconds;
  }

  Future<Map<String, Map<String, dynamic>>?> pruneExpiredTombstonesImpl(Map<String, Map<String, dynamic>> latest) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final rec = await _readRemoteIndexRecord();
      final now = clock.now().millisecondsSinceEpoch;
      final expired = [for (final e in rec.entries.values) if (_isExpiredTombstone(e, now)) e['key'] as String];
      if (expired.isEmpty) return rec.entries;
      final next = Map<String, Map<String, dynamic>>.from(rec.entries)..removeWhere((k, _) => expired.contains(k));
      final sorted = next.values.toList()..sort((a, b) => (a['key'] as String).compareTo(b['key'] as String));
      final bytes = await _encryptIndex({'proto': 1, 'updatedAt': now, 'entries': sorted});
      final ok = await storage.writeObjectCas(SyncMediaService.indexObject, bytes, rec.version);
      if (!ok) continue;
      final verify = await _readRemoteIndex();
      if (expired.every((k) => !verify.containsKey(k))) return verify;
    }
    return latest;
  }

  Future<void> pruneExpiredLocalDeletedRowsImpl() async {
    final now = clock.now().millisecondsSinceEpoch;
    final rows = await (db.select(db.attachments)..where((a) => a.deletedAt.isNotNull())).get();
    for (final r in rows) {
      final age = now - r.deletedAt!;
      final expired = tombstoneRetention <= Duration.zero ? age >= 0 : age > tombstoneRetention.inMilliseconds;
      if (!expired) continue;
      final gid = await _ownerGid(r.ownerType, r.ownerId);
      if (gid == null) continue;
      final key = SyncMediaService.entryKey(r.ownerType, gid, r.sha256, r.fileName);
      // 仅在远端墓碑已清理（或从未上传过）时删除本地行，避免反复复活
      final remote = await _readRemoteIndex();
      if (remote.containsKey(key)) continue;
      await (db.delete(db.attachments)..where((a) => a.id.equals(r.id))).go();
      await attachments.purgeFileIfUnused(r.localPath);
    }
  }

  Future<Uint8List?> downloadPlainImpl(String sha, Map<String, Uint8List?> cache) async {
    if (cache.containsKey(sha)) return cache[sha];
    final raw = await storage.readObject('${SyncMediaService.mediaPrefix}$sha.bin');
    if (raw == null) {
      cache[sha] = null;
      return null;
    }
    final plain = await BackupCrypto.decryptWithKey(raw, syncKey);
    cache[sha] = plain;
    return plain;
  }
}
