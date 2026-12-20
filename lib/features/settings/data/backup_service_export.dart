part of 'backup_service.dart';

/// 导出与备份文件枚举（从主服务拆出；通过顶层 helper 访问同一 library 的私有成员）。
/// 数据表快照收集实现位于 backup_service_export_data.dart。
Future<Directory> backupDirOf(BackupService s) async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory(p.join(base.path, 'backups'));
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<List<File>> listBackupsOf(BackupService s) async {
  final d = await backupDirOf(s);
  final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.zip') || f.path.endsWith('.backup')).toList();
  files.sort((a, b) => b.path.compareTo(a.path));
  return files;
}

/// 导出备份：默认明文 zip；传 password 时用 AES-256-GCM 加密为 .backup（RFC-018）。
Future<File> exportBackupOf(BackupService s, {String? password}) async {
  if (password != null && password.isNotEmpty && password.length < 12) {
    throw const FormatException('备份密码至少 12 位');
  }
  final data = await dumpBackupData(s);
  final encrypted = password != null && password.isNotEmpty;
  // 图片目录占位由 backup_codec 统一维护（images/README.txt）；重计算放后台 isolate
  final bytes = await encodeBackupInIsolate(data, password: encrypted ? password : null);
  final now = s.clock.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final ext = encrypted ? 'backup' : 'zip';
  final name = 'mylife_backup_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}.$ext';
  final dir = await backupDirOf(s);
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  return file;
}

/// 云同步上传（v3）：用 256-bit 高熵同步密钥（HKDF-SHA256 + AES-256-GCM）生成容器字节。
Future<Uint8List> exportEncryptedBytesWithKeyOf(BackupService s, Uint8List key) async {
  final data = await dumpBackupData(s);
  return encodeBackupInIsolate(data, key: key);
}

/// 仅用于云同步上传（旧口令兼容）：在内存中生成加密备份容器字节（AES-256-GCM，绝不明文出网）。
Future<Uint8List> exportEncryptedBytesOf(BackupService s, String password) async {
  if (password.length < 12) throw const FormatException('同步加密口令至少 12 位');
  final data = await dumpBackupData(s);
  return encodeBackupInIsolate(data, password: password);
}
