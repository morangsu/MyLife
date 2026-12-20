part of 'ai_tool_executor.dart';

/// AI 工具执行器：交易创建/改金额与预算写入处理（从主文件拆出）。
extension AiToolExecutorLedger on AiToolExecutor {
  Future<AiToolResult> createTransactionImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final kind = a['kind']?.toString();
    if (kind != 'expense' && kind != 'income') {
      throw AiToolViolation(AppStrings.trData('createTransaction 仅支持 kind=expense/income（禁止 transfer）'));
    }
    final amount = _requireInt(a, 'amount_cents');
    if (amount <= 0 || amount > Money.maxCents) throw AiToolViolation(AppStrings.trData('金额非法'));
    var dateArg = a['local_date']?.toString().trim();
    if (dateArg != null && dateArg.isEmpty) dateArg = null;
    final occurred = _parseOccurred(a['occurred_at']);
    DateTime when;
    if (occurred != null) {
      when = occurred;
      if (dateArg != null && localDate(when) != dateArg) {
        throw AiToolViolation(AppStrings.trData('occurred_at 与 local_date 不一致'));
      }
    } else if (dateArg != null) {
      try {
        final d = parseLocalDate(dateArg);
        when = DateTime(d.year, d.month, d.day, 12);
      } catch (_) {
        throw AiToolViolation(AppStrings.trData('local_date 格式应为 YYYY-MM-DD'));
      }
    } else {
      throw AiToolViolation(AppStrings.trData('缺少 occurred_at / local_date'));
    }
    final categoryId = _optionalInt(a, 'category_id');
    final tagList = _readTags(a['tags_json']);
    final note = a['note']?.toString();
    final nowMs = clock.now().millisecondsSinceEpoch;
    final snapshot = <String, dynamic>{
      'kind': kind,
      'subtype': 'plain',
      'amount_cents': amount,
      'category_id': categoryId,
      'tags_json': TagService.encode(tagList),
      'note': note,
      'occurred_at': when.millisecondsSinceEpoch,
      'local_date': localDate(when),
    };

    return db.transaction(() async {
      if (categoryId != null) {
        final cat = await (db.select(db.categories)..where((c) => c.id.equals(categoryId))).getSingleOrNull();
        if (cat == null || cat.archivedAt != null) throw AiToolViolation(AppStrings.trData('分类不存在或已归档'));
      }
      final id = await db.into(db.transactions).insert(TransactionsCompanion.insert(
            kind: kind!,
            subtype: const Value('plain'),
            amountCents: amount,
            categoryId: Value(categoryId),
            tagsJson: Value(TagService.encode(tagList)),
            note: Value(note),
            occurredAt: when.millisecondsSinceEpoch,
            localDate: localDate(when),
            source: const Value('ai'),
            aiGenerated: const Value(true),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagList);
      final auditId = await _audit(
        action: 'create',
        entityType: 'transaction',
        entityId: id,
        before: null,
        after: {...snapshot, '_updated_at': nowMs},
      );
      await ledger.checkBudgetAlerts(monthKey(when));
      return AiToolResult(
        tool: spec.name,
        entityType: 'transaction',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: snapshot,
      );
    });
  }

  // ---------- updateTransactionAmount ----------

  Future<AiToolResult> updateTransactionAmountImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) async {
    if (targetId == null) throw AiToolViolation(AppStrings.trData('缺少 target_id'));
    final amount = _requireInt(a, 'amount_cents');
    if (amount <= 0 || amount > Money.maxCents) throw AiToolViolation(AppStrings.trData('金额非法'));
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final txn = await ledger.getById(targetId);
      if (txn == null || txn.deletedAt != null) throw AiToolViolation(AppStrings.trData('流水不存在'));
      if (txn.subtype == 'repayable') {
        throw AiToolViolation(AppStrings.trData('回本项金额不可由 AI 修改（RFC-007）'));
      }
      await (db.update(db.transactions)..where((t) => t.id.equals(targetId)))
          .write(TransactionsCompanion(amountCents: Value(amount), updatedAt: Value(nowMs)));
      final before = {'amount_cents': txn.amountCents, '_updated_at': txn.updatedAt};
      final after = {'amount_cents': amount, '_updated_at': nowMs};
      final auditId = await _audit(
        action: 'update',
        entityType: 'transaction',
        entityId: targetId,
        before: before,
        after: after,
      );
      await ledger.checkBudgetAlerts(txn.localDate.substring(0, 7));
      return AiToolResult(
        tool: spec.name,
        entityType: 'transaction',
        entityId: targetId,
        action: 'update',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: ['amount_cents'],
        before: before,
        after: after,
      );
    });
  }

  // ---------- upsertBudget ----------

  Future<AiToolResult> upsertBudgetImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final month = a['month']?.toString() ?? monthKey(clock.now());
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) throw AiToolViolation(AppStrings.trData('month 格式应为 YYYY-MM'));
    final categoryId = _optionalInt(a, 'category_id') ?? 0;
    final limit = _requireInt(a, 'limit_cents');
    if (limit <= 0) throw AiToolViolation(AppStrings.trData('预算上限必须大于 0'));
    return db.transaction(() async {
      final existing = await (db.select(db.budgets)
            ..where((b) => b.month.equals(month) & b.categoryId.equals(categoryId)))
          .getSingleOrNull();
      await ledger.upsertBudget(month: month, categoryId: categoryId, limitCents: limit);
      final afterRow = await (db.select(db.budgets)
            ..where((b) => b.month.equals(month) & b.categoryId.equals(categoryId)))
          .getSingle();
      final action = existing == null ? 'create' : 'update';
      final before = existing == null
          ? null
          : {'limit_cents': existing.limitCents, '_updated_at': existing.updatedAt};
      final after = {'limit_cents': afterRow.limitCents, 'month': month, 'category_id': categoryId, '_updated_at': afterRow.updatedAt};
      final auditId = await _audit(
        action: action,
        entityType: 'budget',
        entityId: afterRow.id,
        before: before,
        after: after,
      );
      return AiToolResult(
        tool: spec.name,
        entityType: 'budget',
        entityId: afterRow.id,
        action: action,
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        before: before,
        after: after,
      );
    });
  }

  // ---------- createJournal ----------
}
