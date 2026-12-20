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
part 'sync_media_service_helpers.dart';
part 'sync_media_service_cleanup.dart';
part 'sync_media_service_sync.dart';
part 'sync_media_service_sync_phases.dart';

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

  Future<Uint8List> _encryptIndex(Map<String, dynamic> doc) => SyncMediaHelpers(this).encryptIndexImpl(doc);
  Future<Map<String, Map<String, dynamic>>> _decodeIndex(Uint8List raw) => SyncMediaHelpers(this).decodeIndexImpl(raw);
  Future<({Map<String, Map<String, dynamic>> entries, String? version})> _readRemoteIndexRecord() => SyncMediaHelpers(this).readRemoteIndexRecordImpl();
  Future<Map<String, Map<String, dynamic>>> _readRemoteIndex() => SyncMediaHelpers(this).readRemoteIndexImpl();
  Future<String?> _ownerGid(String ownerType, int ownerId) => SyncMediaHelpers(this).ownerGidImpl(ownerType, ownerId);
  Future<int?> _ownerLocalId(String ownerType, String ownerGid) => SyncMediaHelpers(this).ownerLocalIdImpl(ownerType, ownerGid);
  bool _sameActive(Map<String, dynamic> a, Map<String, dynamic> b) => SyncMediaHelpers(this).sameActiveImpl(a, b);
  bool _equivalent(Map<String, dynamic> a, Map<String, dynamic> b) => SyncMediaHelpers(this).equivalentImpl(a, b);

  Future<MediaSyncReport> sync() => SyncMediaSync(this).syncImpl();

  bool _isExpiredTombstone(Map<String, dynamic> e, int now) => SyncMediaCleanup(this).isExpiredTombstoneImpl(e, now);
  Future<Map<String, Map<String, dynamic>>?> _pruneExpiredTombstones(Map<String, Map<String, dynamic>> latest) => SyncMediaCleanup(this).pruneExpiredTombstonesImpl(latest);
  Future<void> _pruneExpiredLocalDeletedRows() => SyncMediaCleanup(this).pruneExpiredLocalDeletedRowsImpl();
  Future<Uint8List?> _downloadPlain(String sha, Map<String, Uint8List?> cache) => SyncMediaCleanup(this).downloadPlainImpl(sha, cache);
}
