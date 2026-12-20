import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../attachments/data/attachment_service.dart';
import 'backup_codec.dart';

part 'backup_service_export.dart';
part 'backup_service_export_data.dart';
part 'backup_service_import_merge.dart';
part 'backup_service_merge.dart';
part 'backup_import_mappers.dart';
part 'backup_import_mappers_data.dart';
part 'backup_import_mappers_post.dart';
part 'backup_merge_phases.dart';
part 'backup_merge_phases_data.dart';

/// 本地备份（§10.1 / RFC-030）：
/// - zip 包：data.json（schema_version=1 + 全部表数据）+ images/
/// - 恢复：严格两阶段（关联列置 NULL 插入 → 建 ID 映射 → 第二遍 UPDATE 回填），同一事务
class BackupService {
  final AppDatabase db;
  final Clock clock;
  final AttachmentService attachments;

  BackupService(this.db, this.clock, {AttachmentService? attachments})
      : attachments = attachments ?? AttachmentService(db: db, clock: clock);

  static const int schemaVersion = 3;

  Future<Directory> backupDir() => backupDirOf(this);
  Future<List<File>> listBackups() => listBackupsOf(this);
  Future<File> exportBackup({String? password}) => exportBackupOf(this, password: password);
  Future<Uint8List> exportEncryptedBytesWithKey(Uint8List key) => exportEncryptedBytesWithKeyOf(this, key);
  Future<Uint8List> exportEncryptedBytes(String password) => exportEncryptedBytesOf(this, password);

  /// 从备份文件恢复（整库替换），返回恢复报告。加密 .backup 需提供 password 或同步 key。
  Future<String> importBackup(File file, {String? password, Uint8List? key}) =>
      BackupImportMergeOps(this).importBackupImpl(file, password: password, key: key);

  Future<String> mergeBackup(File file, {String? password, Uint8List? key}) =>
      BackupMergeOps(this).mergeBackupImpl(file, password: password, key: key);

  /// 合并恢复（优化 10）：在当前数据之上并入备份内容（不删除现有记录）。
  /// 复用整库恢复逻辑在临时内存库解析备份（含解密/校验/ID 重映射），再按自然键去重后并入主库；
  /// 向量/AI 审计/同步状态/预算提醒去抖标记不合并（可重建索引/重算）。

  static String _txnKey(int occurredAt, String kind, int amountCents, String localDate, String? note, bool deleted) =>
      '$occurredAt|$kind|$amountCents|$localDate|${note ?? ''}|${deleted ? 1 : 0}';

  static String _safeName(String name) {
    final base = name.split(RegExp(r'[\\/]')).last.trim();
    return base.isEmpty ? 'attachment' : base;
  }

  static double? _optDouble(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }
}
