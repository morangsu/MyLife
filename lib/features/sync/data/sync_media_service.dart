import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../attachments/data/attachment_service.dart';
import '../../settings/data/backup_crypto.dart';
import '../../settings/data/cloud_object_storage.dart';
import '../domain/sync_models.dart';

class MediaSyncReport {
  final int uploadedEntries;
  final int uploadedBlobs;
  final int downloadedEntries;
  final int appliedDeletes;
  const MediaSyncReport({this.uploadedEntries = 0, this.uploadedBlobs = 0, this.downloadedEntries = 0, this.appliedDeletes = 0});
  int get applied => downloadedEntries + appliedDeletes;
}

/// 重要附件媒体同步：只处理 attachments 表中发票/保单的图片与 PDF。
/// - 本地明文文件（已用设备密钥加密）读取后，用同步密钥 v3 容器重新加密上传到 `<P>.d/media/<sha256>.bin`（内容寻址去重）；
/// - `<P>.d/media-index.bin` 保存加密的元数据索引（ownerType + 交易 gid + sha + 文件名 + mime + 删除墓碑）；
/// - 不做 PDF 解析/OCR/内置渲染；其它图片/临时文件永不上传。
class SyncMediaService {
  final AppDatabase db;
  final Clock clock;
  final CloudObjectStorage storage;
  final Uint8List syncKey;
  final AttachmentService attachments;
  final Duration tombstoneRetention;
  bool _busy = false;

  static const String indexObject = 'media-index.bin';
  static const String mediaPrefix = 'media/';

  SyncMediaService({
    required this.db,
    required this.clock,
    required this.storage,
    required this.syncKey,
    required this.attachments,
    this.tombstoneRetention = const Duration(days: 180),
  });

  static String entryKey(String ownerType, String ownerGid, String sha, String fileName) => jsonEncode([ownerType, ownerGid, sha, fileName]);

  Map<String, dynamic> _entry({
    required String ownerType,
    required String ownerGid,
    required String sha,
    required String fileName,
    required String mime,
    required int size,
    required int updatedAt,
    int? deletedAt,
  }) => {
        'key': entryKey(ownerType, ownerGid, sha, fileName),
        'ownerType': ownerType,
        'ownerGid': ownerGid,
        'sha256': sha,
        'fileName': fileName,
        'mime': mime,
        'sizeBytes': size,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
      };

  Future<Uint8List> _encryptIndex(Map<String, dynamic> doc) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
    return BackupCrypto.encryptWithKey(plain, syncKey);
  }

  Future<Map<String, Map<String, dynamic>>> _decodeIndex(Uint8List raw) async {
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

  Future<({Map<String, Map<String, dynamic>> entries, String? version})> _readRemoteIndexRecord() async {
    final rec = await storage.readObjectRecord(indexObject);
    if (rec == null) return (entries: <String, Map<String, dynamic>>{}, version: null);
    return (entries: await _decodeIndex(rec.bytes), version: rec.version);
  }

  Future<Map<String, Map<String, dynamic>>> _readRemoteIndex() async => (await _readRemoteIndexRecord()).entries;

  Future<String?> _ownerGid(String ownerType, int ownerId) async {
    final table = ownerType == 'invoice' ? 'invoices' : ownerType == 'insurance' ? 'insurances' : null;
    if (table == null) return null;
    final exists = await db.customSelect('SELECT transaction_id FROM "$table" WHERE transaction_id = ? LIMIT 1', variables: [Variable<Object>(ownerId)]).get();
    if (exists.isEmpty) return null;
    final rows = await (db.select(db.syncItems)..where((s) => s.entityType.equals('transactions') & s.localKey.equals('$ownerId'))).get();
    if (rows.isEmpty) return null;
    return rows.first.gid;
  }

  Future<int?> _ownerLocalId(String ownerType, String ownerGid) async {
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

  bool _sameActive(Map<String, dynamic> a, Map<String, dynamic> b) {
    return a['deletedAt'] == null &&
        b['deletedAt'] == null &&
        a['ownerType'] == b['ownerType'] &&
        a['ownerGid'] == b['ownerGid'] &&
        a['sha256'] == b['sha256'] &&
        a['fileName'] == b['fileName'] &&
        a['mime'] == b['mime'] &&
        ((a['sizeBytes'] as num?)?.toInt() ?? 0) == ((b['sizeBytes'] as num?)?.toInt() ?? 0);
  }

  bool _equivalent(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a['deletedAt'] != null || b['deletedAt'] != null) {
      return a['deletedAt'] != null && b['deletedAt'] != null;
    }
    return _sameActive(a, b);
  }

  Future<MediaSyncReport> sync() async {
    if (_busy) throw const SyncException('媒体同步正在进行中');
    if (syncKey.length != 32) throw const SyncException('同步密钥长度非法');
    _busy = true;
    try {
      final remote = await _readRemoteIndex();
      final now = clock.now().millisecondsSinceEpoch;
      final blobCache = <String, Uint8List?>{};
      var downloaded = 0;
      var appliedDeletes = 0;
      var uploadedEntries = 0;
      var uploadedBlobs = 0;

      // 1) 先应用远端索引（新增/恢复/删除）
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

      // 2) 收集本地新增/更新/删除墓碑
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
        final key = entryKey(ownerType, ownerGid, sha, row.fileName);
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

      // 3) 只上传确实需要的图片/PDF 媒体 blob
      for (final entry in pendingBlobs.entries) {
        final sha = entry.key;
        if (activeRemoteShas.contains(sha)) continue;
        final plain = entry.value.plain;
        if (plain == null) continue;
        final enc = await BackupCrypto.encryptWithKey(plain, syncKey);
        await storage.writeObject('$mediaPrefix$sha.bin', enc);
        activeRemoteShas.add(sha);
        uploadedBlobs++;
      }

      // 4) 合并写回媒体索引并核对（CAS 优先；无版本能力时写后回读）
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
          final written = await storage.writeObjectCas(indexObject, bytes, rec.version);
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

      // 5) 媒体 blob GC：墓碑对应且不再被任何 active 条目引用的 blob 可删除（墓碑保留防复活）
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
          await storage.deleteObject('$mediaPrefix$sha.bin');
        } catch (_) {}
      }

      // 6) 过期墓碑清理（默认 180 天；保留期内墓碑用于阻止离线设备复活）
      final pruned = await _pruneExpiredTombstones(latestEntries);
      if (pruned != null) latestEntries = pruned;
      await _pruneExpiredLocalDeletedRows();
      return MediaSyncReport(uploadedEntries: uploadedEntries, uploadedBlobs: uploadedBlobs, downloadedEntries: downloaded, appliedDeletes: appliedDeletes);
    } finally {
      _busy = false;
    }
  }

  bool _isExpiredTombstone(Map<String, dynamic> e, int now) {
    final deletedAt = (e['deletedAt'] as num?)?.toInt();
    if (deletedAt == null) return false;
    final age = now - deletedAt;
    if (tombstoneRetention <= Duration.zero) return age >= 0;
    return age > tombstoneRetention.inMilliseconds;
  }

  Future<Map<String, Map<String, dynamic>>?> _pruneExpiredTombstones(Map<String, Map<String, dynamic>> latest) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final rec = await _readRemoteIndexRecord();
      final now = clock.now().millisecondsSinceEpoch;
      final expired = [for (final e in rec.entries.values) if (_isExpiredTombstone(e, now)) e['key'] as String];
      if (expired.isEmpty) return rec.entries;
      final next = Map<String, Map<String, dynamic>>.from(rec.entries)..removeWhere((k, _) => expired.contains(k));
      final sorted = next.values.toList()..sort((a, b) => (a['key'] as String).compareTo(b['key'] as String));
      final bytes = await _encryptIndex({'proto': 1, 'updatedAt': now, 'entries': sorted});
      final ok = await storage.writeObjectCas(indexObject, bytes, rec.version);
      if (!ok) continue;
      final verify = await _readRemoteIndex();
      if (expired.every((k) => !verify.containsKey(k))) return verify;
    }
    return latest;
  }

  Future<void> _pruneExpiredLocalDeletedRows() async {
    final now = clock.now().millisecondsSinceEpoch;
    final rows = await (db.select(db.attachments)..where((a) => a.deletedAt.isNotNull())).get();
    for (final r in rows) {
      final age = now - r.deletedAt!;
      final expired = tombstoneRetention <= Duration.zero ? age >= 0 : age > tombstoneRetention.inMilliseconds;
      if (!expired) continue;
      final gid = await _ownerGid(r.ownerType, r.ownerId);
      if (gid == null) continue;
      final key = entryKey(r.ownerType, gid, r.sha256, r.fileName);
      // 仅在远端墓碑已清理（或从未上传过）时删除本地行，避免反复复活
      final remote = await _readRemoteIndex();
      if (remote.containsKey(key)) continue;
      await (db.delete(db.attachments)..where((a) => a.id.equals(r.id))).go();
      await attachments.purgeFileIfUnused(r.localPath);
    }
  }

  Future<Uint8List?> _downloadPlain(String sha, Map<String, Uint8List?> cache) async {
    if (cache.containsKey(sha)) return cache[sha];
    final raw = await storage.readObject('$mediaPrefix$sha.bin');
    if (raw == null) {
      cache[sha] = null;
      return null;
    }
    final plain = await BackupCrypto.decryptWithKey(raw, syncKey);
    cache[sha] = plain;
    return plain;
  }
}