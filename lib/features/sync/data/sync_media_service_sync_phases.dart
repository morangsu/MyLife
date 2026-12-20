part of 'sync_media_service.dart';

/// 同步媒体服务：主同步流程的分阶段实现（从主文件拆出）。
extension SyncMediaSyncPhases on SyncMediaService {
  Future<({int downloaded, int appliedDeletes})> applyRemoteEntriesImpl(
      Map<String, Map<String, dynamic>> remote, int now, Map<String, Uint8List?> blobCache) async {
    var downloaded = 0;
    var appliedDeletes = 0;
    final entries = remote.values.toList()..sort((a, b) => ((a['updatedAt'] as num?)?.toInt() ?? 0).compareTo((b['updatedAt'] as num?)?.toInt() ?? 0));
    for (final e in entries) {
      final ownerType = e['ownerType'] as String?;
      final ownerGid = e['ownerGid'] as String?;
      final sha = e['sha256'] as String?;
      final fileName = e['fileName'] as String?;
      final mime = (e['mime'] as String? ?? '').toLowerCase();
      if (ownerType == null || ownerGid == null || sha == null || sha.isEmpty || fileName == null) continue;
      if (ownerType != 'invoice' && ownerType != 'insurance') continue;
      if (!AttachmentService.allowedMimes.contains(mime)) continue;
      final ownerId = await _ownerLocalId(ownerType, ownerGid);
      if (ownerId == null) continue;
      final entryUpdated = (e['updatedAt'] as num?)?.toInt() ?? 0;
      final deletedAt = (e['deletedAt'] as num?)?.toInt();
      final existingRows = await (db.select(db.attachments)
            ..where((a) =>
                a.ownerType.equals(ownerType) &
                a.ownerId.equals(ownerId) &
                a.sha256.equals(sha) &
                a.fileName.equals(fileName)))
          .get();
      final existing = existingRows.isEmpty ? null : existingRows.first;
      if (deletedAt != null) {
        if (existing != null && existing.deletedAt == null && entryUpdated >= existing.updatedAt) {
          await attachments.softDelete(existing.id);
          appliedDeletes++;
        }
        continue;
      }
      final hasFile = existing != null && await attachments.fileExists(existing.localPath);
      if (existing != null && existing.deletedAt != null && entryUpdated < existing.updatedAt) {
        continue; // 本地删除更新，保留墓碑并由下方上传
      }
      if (existing == null || !hasFile) {
        final plain = await _downloadPlain(sha, blobCache);
        if (plain == null) continue;
        final localPath = await attachments.persistPlainBytes(plain: plain, sha: sha, mime: mime, fileName: fileName);
        final size = (e['sizeBytes'] as num?)?.toInt() ?? plain.length;
        if (existing == null) {
          await db.into(db.attachments).insert(AttachmentsCompanion.insert(
                ownerType: ownerType,
                ownerId: ownerId,
                sha256: sha,
                fileName: fileName,
                mime: mime,
                sizeBytes: Value(size > 0 ? size : plain.length),
                localPath: localPath,
                deletedAt: const Value(null),
                createdAt: entryUpdated > 0 ? entryUpdated : now,
                updatedAt: entryUpdated > 0 ? entryUpdated : now,
              ));
          downloaded++;
        } else {
          await (db.update(db.attachments)..where((a) => a.id.equals(existing.id))).write(AttachmentsCompanion(
            localPath: Value(localPath),
            mime: Value(mime),
            sizeBytes: Value(size > 0 ? size : plain.length),
            deletedAt: const Value(null),
            updatedAt: Value(max(existing.updatedAt, entryUpdated)),
          ));
          downloaded++;
        }
      } else if (existing.mime != mime || existing.sizeBytes != ((e['sizeBytes'] as num?)?.toInt() ?? existing.sizeBytes)) {
        if (entryUpdated > existing.updatedAt) {
          await (db.update(db.attachments)..where((a) => a.id.equals(existing.id))).write(AttachmentsCompanion(
            mime: Value(mime),
            sizeBytes: Value((e['sizeBytes'] as num?)?.toInt() ?? existing.sizeBytes),
            updatedAt: Value(entryUpdated),
          ));
        }
      }
    }
    return (downloaded: downloaded, appliedDeletes: appliedDeletes);
  }

  Future<({
    Map<String, Map<String, dynamic>> updates,
    Map<String, ({String localPath, Uint8List? plain})> pendingBlobs,
    Set<String> activeRemoteShas,
  })> collectLocalChangesImpl(Map<String, Map<String, dynamic>> remote) async {
    final allLocal = await db.select(db.attachments).get();
    final updates = <String, Map<String, dynamic>>{};
    final pendingBlobs = <String, ({String localPath, Uint8List? plain})>{};
    final activeRemoteShas = <String>{
      for (final e in remote.values)
        if (e['deletedAt'] == null && e['sha256'] is String) e['sha256'] as String,
    };
    for (final row in allLocal) {
      final ownerType = row.ownerType;
      if (ownerType != 'invoice' && ownerType != 'insurance') continue;
      final ownerGid = await _ownerGid(ownerType, row.ownerId);
      if (ownerGid == null) continue;
      var sha = row.sha256;
      var size = row.sizeBytes;
      var mime = row.mime.toLowerCase();
      if (row.deletedAt == null && !AttachmentService.allowedMimes.contains(mime)) {
        mime = AttachmentService.mimeForFileName(row.fileName);
        if (!AttachmentService.allowedMimes.contains(mime)) continue;
      }
      if (row.deletedAt == null && sha.isEmpty) {
        final plain = await attachments.readPlainOrNull(row.localPath);
        if (plain == null) continue;
        sha = crypto.sha256.convert(plain).toString();
        size = plain.length;
        await attachments.updateLegacyIdentity(row, sha: sha, size: size);
      }
      if (sha.isEmpty) continue;
      final key = SyncMediaService.entryKey(ownerType, ownerGid, sha, row.fileName);
      if (row.deletedAt != null) {
        final desired = _entry(
          ownerType: ownerType,
          ownerGid: ownerGid,
          sha: sha,
          fileName: row.fileName,
          mime: mime,
          size: size,
          updatedAt: row.updatedAt,
          deletedAt: row.deletedAt,
        );
        final ex = remote[key];
        if (ex != null && ex['deletedAt'] != null) continue;
        if (ex != null && ((ex['updatedAt'] as num?)?.toInt() ?? 0) > row.updatedAt) continue;
        updates[key] = desired;
        continue;
      }
      final ex = remote[key];
      final desiredBase = _entry(
        ownerType: ownerType,
        ownerGid: ownerGid,
        sha: sha,
        fileName: row.fileName,
        mime: mime,
        size: size,
        updatedAt: row.updatedAt,
      );
      final needsIndex = !(ex != null && _sameActive(ex, desiredBase));
      final needsBlob = !activeRemoteShas.contains(sha);
      if (!needsIndex && !needsBlob) continue;
      final plain = await attachments.readPlainOrNull(row.localPath);
      if (plain == null) continue;
      if (needsIndex) {
        final stamp = max(row.updatedAt, ((ex?['updatedAt'] as num?)?.toInt() ?? 0));
        final desired = Map<String, dynamic>.from(desiredBase);
        desired['updatedAt'] = stamp;
        updates[key] = desired;
        pendingBlobs[sha] = (localPath: row.localPath, plain: plain);
      }
      if (needsBlob && !pendingBlobs.containsKey(sha)) {
        pendingBlobs[sha] = (localPath: row.localPath, plain: plain);
      }
    }
    return (updates: updates, pendingBlobs: pendingBlobs, activeRemoteShas: activeRemoteShas);
  }

  Future<int> uploadPendingBlobsImpl(
      Map<String, ({String localPath, Uint8List? plain})> pendingBlobs, Set<String> activeRemoteShas) async {
    var uploadedBlobs = 0;
    for (final entry in pendingBlobs.entries) {
      final sha = entry.key;
      if (activeRemoteShas.contains(sha)) continue;
      final plain = entry.value.plain;
      if (plain == null) continue;
      final enc = await BackupCrypto.encryptWithKey(plain, syncKey);
      await storage.writeObject('${SyncMediaService.mediaPrefix}$sha.bin', enc);
      activeRemoteShas.add(sha);
      uploadedBlobs++;
    }
    return uploadedBlobs;
  }

  Future<({Map<String, Map<String, dynamic>> latestEntries, int uploadedEntries})> mergeRemoteIndexImpl(
      Map<String, Map<String, dynamic>> remote, Map<String, Map<String, dynamic>> updates) async {
    var uploadedEntries = 0;
    var latestEntries = remote;
    if (updates.isNotEmpty) {
      var ok = false;
      for (var attempt = 0; attempt < 5 && !ok; attempt++) {
        final rec = await _readRemoteIndexRecord();
        final current = Map<String, Map<String, dynamic>>.from(rec.entries);
        for (final desired in updates.values) {
          final key = desired['key'] as String;
          final ex = current[key];
          if (ex == null) {
            current[key] = desired;
            continue;
          }
          final exU = (ex['updatedAt'] as num?)?.toInt() ?? 0;
          final newU = (desired['updatedAt'] as num?)?.toInt() ?? 0;
          if (newU > exU || (newU == exU && desired['deletedAt'] != null && ex['deletedAt'] == null)) {
            current[key] = desired;
          } else if (newU == exU && _equivalent(ex, desired)) {
            current[key] = desired;
          }
        }
        final sorted = current.values.toList()..sort((a, b) => (a['key'] as String).compareTo(b['key'] as String));
        final bytes = await _encryptIndex({'proto': 1, 'updatedAt': clock.now().millisecondsSinceEpoch, 'entries': sorted});
        final written = await storage.writeObjectCas(SyncMediaService.indexObject, bytes, rec.version);
        if (!written) continue;
        final verify = await _readRemoteIndex();
        latestEntries = verify;
        ok = true;
        for (final desired in updates.values) {
          final got = verify[desired['key']];
          if (got == null || !_equivalent(got, desired)) {
            ok = false;
            break;
          }
        }
      }
      if (!ok) throw const SyncException('媒体索引更新冲突，请重试');
      uploadedEntries = updates.length;
    } else {
      final rec = await _readRemoteIndexRecord();
      latestEntries = rec.entries;
    }
    return (latestEntries: latestEntries, uploadedEntries: uploadedEntries);
  }

  Future<Map<String, Map<String, dynamic>>> gcAndPruneImpl(Map<String, Map<String, dynamic>> latestEntries) async {
    final activeShas = <String>{
      for (final e in latestEntries.values)
        if (e['deletedAt'] == null && e['sha256'] is String) e['sha256'] as String,
    };
    final tombShas = <String>{
      for (final e in latestEntries.values)
        if (e['deletedAt'] != null && e['sha256'] is String) e['sha256'] as String,
    };
    for (final sha in tombShas.difference(activeShas)) {
      try {
        await storage.deleteObject('${SyncMediaService.mediaPrefix}$sha.bin');
      } catch (_) {}
    }

    // 6) 过期墓碑清理（默认 180 天；保留期内墓碑用于阻止离线设备复活）
    final pruned = await _pruneExpiredTombstones(latestEntries);
    if (pruned != null) latestEntries = pruned;
    await _pruneExpiredLocalDeletedRows();
    return latestEntries;
  }
}
