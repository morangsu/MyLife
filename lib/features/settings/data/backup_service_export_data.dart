part of 'backup_service.dart';

/// 导出数据收集（从 backup_service_export.dart 按分组拆出）：读取全部表快照并编码附件文件。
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
