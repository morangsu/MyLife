part of 'backup_service.dart';

/// 导出与备份文件枚举（从主服务拆出；通过顶层 helper 访问同一 library 的私有成员）。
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

Future<Map<String, dynamic>> dumpBackupData(BackupService s) async {
  final txns = await s.db.select(s.db.transactions).get();
  final cats = await s.db.select(s.db.categories).get();
  final repays = await s.db.select(s.db.repayableItems).get();
  final usages = await s.db.select(s.db.usageLogs).get();
  final subs = await s.db.select(s.db.subscriptions).get();
  final ins = await s.db.select(s.db.insurances).get();
  final invs = await s.db.select(s.db.invoices).get();
  final cards = await s.db.select(s.db.creditCards).get();
  final bills = await s.db.select(s.db.creditCardBills).get();
  final budgets = await s.db.select(s.db.budgets).get();
  final alerts = await s.db.select(s.db.budgetAlerts).get();
  final todos = await s.db.select(s.db.todos).get();
  final journals = await s.db.select(s.db.journals).get();
  final tags = await s.db.select(s.db.tags).get();
  final embs = await s.db.select(s.db.embeddings).get();
  final audits = await s.db.select(s.db.aiAuditLogs).get();
  final syncs = await s.db.select(s.db.syncStates).get();
  final subtasks = await s.db.select(s.db.todoSubtasks).get();
  final foods = await s.db.select(s.db.foods).get();
  final dietLogs = await s.db.select(s.db.dietLogs).get();
  final exerciseLogs = await s.db.select(s.db.exerciseLogs).get();
  final atts = await s.db.select(s.db.attachments).get();
  final attFiles = <String, String>{};
  for (final a in atts) {
    if (attFiles.containsKey(a.localPath)) continue;
    final plain = await s.attachments.readPlainOrNull(a.localPath);
    if (plain != null) attFiles[a.localPath] = base64Encode(plain);
  }
  return {
    'schema_version': BackupService.schemaVersion,
    'exported_at': s.clock.now().millisecondsSinceEpoch,
    'tables': {
      'transactions': [for (final r in txns) r.toJson()],
      'categories': [for (final r in cats) r.toJson()],
      'repayable_items': [for (final r in repays) r.toJson()],
      'usage_logs': [for (final r in usages) r.toJson()],
      'subscriptions': [for (final r in subs) r.toJson()],
      'insurances': [for (final r in ins) r.toJson()],
      'invoices': [for (final r in invs) r.toJson()],
      'credit_cards': [for (final r in cards) r.toJson()],
      'credit_card_bills': [for (final r in bills) r.toJson()],
      'budgets': [for (final r in budgets) r.toJson()],
      'budget_alerts': [for (final r in alerts) r.toJson()],
      'todos': [for (final r in todos) r.toJson()],
      'journals': [for (final r in journals) r.toJson()],
      'tags': [for (final r in tags) r.toJson()],
      'embeddings': [for (final r in embs) r.toJson()],
      'ai_audit_logs': [for (final r in audits) r.toJson()],
      'sync_state': [for (final r in syncs) r.toJson()],
      'todo_subtasks': [for (final r in subtasks) r.toJson()],
      'foods': [for (final r in foods) r.toJson()],
      'diet_logs': [for (final r in dietLogs) r.toJson()],
      'exercise_logs': [for (final r in exerciseLogs) r.toJson()],
      'attachments': [for (final r in atts) r.toJson()],
    },
    'attachment_files': attFiles,
  };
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
