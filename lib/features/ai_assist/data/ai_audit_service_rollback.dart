part of 'ai_audit_service.dart';

/// AI 审计与回滚：创建/更新回滚实现（从主文件拆出）。
extension AiAuditRollback on AiAuditService {
  Future<RollbackOutcome> rollbackCreateImpl(AiAuditLog audit, int nowMs) async {
    switch (audit.entityType) {
      case 'transaction':
        await ledger.softDeleteTransaction(audit.entityId);
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的流水（进入回收站）'));
      case 'journal':
        await journal.softDelete(audit.entityId);
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的日记（进入回收站）'));
      case 'todo':
        await todo.archive(audit.entityId);
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的待办（进入回收站）'));
      case 'budget':
        await ledger.deleteBudget(audit.entityId);
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的预算'));
      case 'diet':
        await (db.update(db.dietLogs)..where((d) => d.id.equals(audit.entityId))).write(
          DietLogsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)),
        );
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的饮食记录（进入回收站）'));
      case 'exercise':
        await (db.update(db.exerciseLogs)..where((e) => e.id.equals(audit.entityId))).write(
          ExerciseLogsCompanion(deletedAt: Value(nowMs), updatedAt: Value(nowMs)),
        );
        return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已撤销 AI 创建的运动记录（进入回收站）'));
      default:
        return RollbackOutcome(status: 'conflict', message: '${AppStrings.trData('该实体类型暂不支持回滚：')}${audit.entityType}');
    }
  }

  Future<RollbackOutcome> rollbackUpdateImpl(AiAuditLog audit, List<String>? fields, int nowMs) async {
    final before = audit.beforeJson != null
        ? (jsonDecode(audit.beforeJson!) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    final after = audit.afterJson != null
        ? (jsonDecode(audit.afterJson!) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    switch (audit.entityType) {
      case 'transaction':
        return _rollbackTransactionUpdate(audit, before, after, fields, nowMs);
      case 'todo':
        return _rollbackTodoUpdate(audit, before, after, fields, nowMs);
      case 'journal':
        return _rollbackJournalUpdate(audit, before, after, fields, nowMs);
      case 'budget':
        return _rollbackBudgetUpdate(audit, before, after, fields, nowMs);
      default:
        return RollbackOutcome(status: 'conflict', message: '${AppStrings.trData('该实体类型暂不支持回滚：')}${audit.entityType}');
    }
  }

  Future<RollbackOutcome> rollbackTransactionUpdateImpl(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final txn = await ledger.getById(audit.entityId);
    if (txn == null || txn.deletedAt != null) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('流水不存在或已删除'));
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterAmount = (after['amount_cents'] as num?)?.toInt();
    final beforeAmount = (before['amount_cents'] as num?)?.toInt();
    if (beforeAmount == null || afterAmount == null) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('审计记录缺少金额快照'));
    }
    final unchanged = afterUpdated != null && txn.updatedAt == afterUpdated && txn.amountCents == afterAmount;
    final restorable = <String>[];
    if (txn.amountCents == afterAmount) restorable.add('amount_cents');
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: AppStrings.trData('该内容在 AI 写入后已被修改，可选部分回滚或放弃'),
          restorableFields: restorable,
        );
      }
      await db.transaction(() async {
        await (db.update(db.transactions)..where((t) => t.id.equals(txn.id)))
            .write(TransactionsCompanion(amountCents: Value(beforeAmount), updatedAt: Value(nowMs)));
        await ledger.checkBudgetAlerts(txn.localDate.substring(0, 7));
      });
      return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已回滚 AI 修改的金额'), appliedFields: ['amount_cents']);
    }
    final wanted = fields.where((f) => f == 'amount_cents' && restorable.contains(f)).toList();
    if (wanted.isEmpty) {
      return RollbackOutcome(
        status: 'conflict',
        message: AppStrings.trData('所选字段已被后续修改，无法回滚'),
        restorableFields: restorable,
      );
    }
    await db.transaction(() async {
      await (db.update(db.transactions)..where((t) => t.id.equals(txn.id)))
          .write(TransactionsCompanion(amountCents: Value(beforeAmount), updatedAt: Value(nowMs)));
      await ledger.checkBudgetAlerts(txn.localDate.substring(0, 7));
    });
    return RollbackOutcome(
      status: fields.length > wanted.length ? 'partial' : 'rolled_back',
      message: AppStrings.trData('已部分回滚：amount_cents'),
      appliedFields: wanted,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> rollbackTodoUpdateImpl(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.todos)..where((t) => t.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('待办不存在或已删除'));
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterTitle = after['title'] as String?;
    final afterDue = (after['due_at'] as num?)?.toInt();
    final afterTags = after['tags_json'] as String?;
    final afterNote = after['note'] as String?;
    final sameTitle = row.title == afterTitle;
    final sameDue = row.dueAt == afterDue;
    final sameTags = row.tagsJson == afterTags;
    final sameNote = row.note == afterNote;
    final unchanged = afterUpdated != null &&
        row.updatedAt == afterUpdated &&
        sameTitle &&
        sameDue &&
        sameTags &&
        sameNote;
    final restorable = <String>[];
    if (sameTitle && before['title'] != afterTitle) restorable.add('title');
    if (sameDue && before['due_at'] != afterDue) restorable.add('due_at');
    if (sameTags && before['tags_json'] != afterTags) restorable.add('tags_json');
    if (sameNote && before['note'] != afterNote) restorable.add('note');
    if (restorable.isEmpty) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('没有可回滚的字段（均已被后续修改）'));
    }
    List<String> toApply;
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: AppStrings.trData('该内容在 AI 写入后已被修改，可选部分回滚或放弃'),
          restorableFields: restorable,
        );
      }
      toApply = restorable;
    } else {
      toApply = fields.where(restorable.contains).toList();
      if (toApply.isEmpty) {
        return RollbackOutcome(status: 'conflict', message: AppStrings.trData('所选字段已被后续修改，无法回滚'), restorableFields: restorable);
      }
    }
    final newDue = toApply.contains('due_at') ? (before['due_at'] as num?)?.toInt() : row.dueAt;
    final dueChanged = newDue != row.dueAt;
    await db.transaction(() async {
      await (db.update(db.todos)..where((t) => t.id.equals(row.id))).write(TodosCompanion(
        title: toApply.contains('title') ? Value((before['title'] as String?) ?? row.title) : const Value.absent(),
        dueAt: toApply.contains('due_at') ? Value(newDue) : const Value.absent(),
        reminded: dueChanged ? const Value(null) : const Value.absent(),
        tagsJson: toApply.contains('tags_json') ? Value((before['tags_json'] as String?) ?? row.tagsJson) : const Value.absent(),
        note: toApply.contains('note') ? Value(before['note'] as String?) : const Value.absent(),
        updatedAt: Value(nowMs),
      ));
    });
    return RollbackOutcome(
      status: fields != null && fields.length > toApply.length ? 'partial' : 'rolled_back',
      message: '${AppStrings.trData('已回滚字段：')}${toApply.join(', ')}',
      appliedFields: toApply,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> rollbackJournalUpdateImpl(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.journals)..where((j) => j.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('日记不存在或已删除'));
    }
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterContent = after['content'] as String?;
    final afterTags = after['tags_json'] as String?;
    final sameContent = row.content == afterContent;
    final sameTags = row.tagsJson == afterTags;
    final unchanged = afterUpdated != null && row.updatedAt == afterUpdated && sameContent && sameTags;
    final restorable = <String>[];
    if (sameContent && before['content'] != afterContent) restorable.add('content');
    if (sameTags && before['tags_json'] != afterTags) restorable.add('tags_json');
    if (restorable.isEmpty) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('没有可回滚的字段（均已被后续修改）'));
    }
    List<String> toApply;
    if (fields == null) {
      if (!unchanged) {
        return RollbackOutcome(
          status: 'conflict',
          message: AppStrings.trData('该内容在 AI 写入后已被修改，可选部分回滚或放弃'),
          restorableFields: restorable,
        );
      }
      toApply = restorable;
    } else {
      toApply = fields.where(restorable.contains).toList();
      if (toApply.isEmpty) {
        return RollbackOutcome(status: 'conflict', message: AppStrings.trData('所选字段已被后续修改，无法回滚'), restorableFields: restorable);
      }
    }
    await (db.update(db.journals)..where((j) => j.id.equals(row.id))).write(JournalsCompanion(
      content: toApply.contains('content') ? Value((before['content'] as String?) ?? row.content) : const Value.absent(),
      tagsJson: toApply.contains('tags_json') ? Value((before['tags_json'] as String?) ?? row.tagsJson) : const Value.absent(),
      updatedAt: Value(nowMs),
    ));
    return RollbackOutcome(
      status: fields != null && fields.length > toApply.length ? 'partial' : 'rolled_back',
      message: '${AppStrings.trData('已回滚字段：')}${toApply.join(', ')}',
      appliedFields: toApply,
      restorableFields: restorable,
    );
  }

  Future<RollbackOutcome> rollbackBudgetUpdateImpl(
      AiAuditLog audit, Map<String, dynamic> before, Map<String, dynamic> after, List<String>? fields, int nowMs) async {
    final row = await (db.select(db.budgets)..where((b) => b.id.equals(audit.entityId))).getSingleOrNull();
    if (row == null) return RollbackOutcome(status: 'conflict', message: AppStrings.trData('预算不存在或已删除'));
    final afterUpdated = (after['_updated_at'] as num?)?.toInt();
    final afterLimit = (after['limit_cents'] as num?)?.toInt();
    final beforeLimit = (before['limit_cents'] as num?)?.toInt();
    if (beforeLimit == null || afterLimit == null) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('审计记录缺少预算快照'));
    }
    final sameLimit = row.limitCents == afterLimit;
    final unchanged = afterUpdated != null && row.updatedAt == afterUpdated && sameLimit;
    final restorable = <String>[if (sameLimit && beforeLimit != afterLimit) 'limit_cents'];
    if (restorable.isEmpty) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('没有可回滚的字段（上限已被后续修改）'));
    }
    if (fields == null && !unchanged) {
      return RollbackOutcome(
        status: 'conflict',
        message: AppStrings.trData('该预算在 AI 写入后已被修改，可选部分回滚或放弃'),
        restorableFields: restorable,
      );
    }
    if (fields != null && !fields.contains('limit_cents')) {
      return RollbackOutcome(status: 'conflict', message: AppStrings.trData('所选字段不可回滚'), restorableFields: restorable);
    }
    await ledger.upsertBudget(month: row.month, categoryId: row.categoryId, limitCents: beforeLimit);
    return RollbackOutcome(status: 'rolled_back', message: AppStrings.trData('已回滚 AI 修改的预算上限'), appliedFields: ['limit_cents']);
  }
}
