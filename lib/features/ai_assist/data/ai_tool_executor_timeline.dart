part of 'ai_tool_executor.dart';

/// AI 工具执行器：日记与待办创建/更新处理（从主文件拆出）。
extension AiToolExecutorTimeline on AiToolExecutor {
  Future<AiToolResult> createJournalImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final content = a['content']?.toString();
    if (content == null || content.trim().isEmpty) throw AiToolViolation(AppStrings.trData('日记内容不能为空'));
    final date = a['local_date']?.toString();
    if (date == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw AiToolViolation(AppStrings.trData('local_date 格式应为 YYYY-MM-DD'));
    }
    final tagList = _readTags(a['tags_json']);
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final existing = await journal.getByDate(date);
      int id;
      String action;
      String finalContent;
      Map<String, dynamic>? before;
      if (existing != null) {
        finalContent = existing.content.isEmpty ? content : '${existing.content}\n\n$content';
        before = {'content': existing.content, 'tags_json': existing.tagsJson, '_updated_at': existing.updatedAt};
        await (db.update(db.journals)..where((j) => j.id.equals(existing.id))).write(JournalsCompanion(
          content: Value(finalContent),
          tagsJson: Value(TagService.encode(tagList)),
          updatedAt: Value(nowMs),
        ));
        id = existing.id;
        action = 'update';
      } else {
        id = await db.into(db.journals).insert(JournalsCompanion.insert(
              localDate: date,
              content: content,
              tagsJson: Value(TagService.encode(tagList)),
              source: const Value('ai'),
              aiGenerated: const Value(true),
              createdAt: nowMs,
              updatedAt: nowMs,
            ));
        action = 'create';
        finalContent = content;
      }
      await tags.sync(tagList);
      final after = {'content': finalContent, 'tags_json': TagService.encode(tagList), '_updated_at': nowMs};
      final auditId = await _audit(
        action: action,
        entityType: 'journal',
        entityId: id,
        before: before,
        after: after,
      );
      return AiToolResult(
        tool: spec.name,
        entityType: 'journal',
        entityId: id,
        action: action,
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        before: before,
        after: after,
      );
    });
  }

  // ---------- createTodo ----------

  Future<AiToolResult> createTodoImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final title = a['title']?.toString().trim() ?? '';
    if (title.isEmpty) throw AiToolViolation(AppStrings.trData('标题不能为空'));
    final dueAt = _optionalInt(a, 'due_at');
    final tagList = _readTags(a['tags_json']);
    final note = a['note']?.toString();
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final id = await db.into(db.todos).insert(TodosCompanion.insert(
            title: title,
            dueAt: Value(dueAt),
            tagsJson: Value(TagService.encode(tagList)),
            note: Value(note),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagList);
      final after = {'title': title, 'due_at': dueAt, 'tags_json': TagService.encode(tagList), 'note': note, '_updated_at': nowMs};
      final auditId = await _audit(
        action: 'create',
        entityType: 'todo',
        entityId: id,
        before: null,
        after: after,
      );
      return AiToolResult(
        tool: spec.name,
        entityType: 'todo',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: after,
      );
    });
  }

  // ---------- updateTodo ----------

  Future<AiToolResult> updateTodoImpl(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) async {
    if (targetId == null) throw AiToolViolation(AppStrings.trData('缺少 target_id'));
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final row = await (db.select(db.todos)..where((t) => t.id.equals(targetId))).getSingleOrNull();
      if (row == null || row.deletedAt != null) throw AiToolViolation(AppStrings.trData('待办不存在'));
      final title = a.containsKey('title') ? (a['title']?.toString().trim() ?? '') : row.title;
      if (title.isEmpty) throw AiToolViolation(AppStrings.trData('标题不能为空'));
      final hasDue = a.containsKey('due_at');
      final newDue = hasDue ? _optionalInt(a, 'due_at') : row.dueAt;
      final dueChanged = hasDue && newDue != row.dueAt;
      final tagList = a.containsKey('tags_json') ? _readTags(a['tags_json']) : TagService.decode(row.tagsJson);
      final newTagsJson = TagService.encode(tagList);
      final note = a.containsKey('note') ? a['note']?.toString() : row.note;
      final before = {
        'title': row.title,
        'due_at': row.dueAt,
        'tags_json': row.tagsJson,
        'note': row.note,
        '_updated_at': row.updatedAt,
      };
      await (db.update(db.todos)..where((t) => t.id.equals(targetId))).write(TodosCompanion(
        title: Value(title),
        dueAt: hasDue ? Value(newDue) : const Value.absent(),
        reminded: dueChanged ? const Value(null) : const Value.absent(),
        tagsJson: Value(newTagsJson),
        note: Value(note),
        updatedAt: Value(nowMs),
      ));
      if (a.containsKey('tags_json')) await tags.sync(tagList);
      final after = {
        'title': title,
        'due_at': newDue,
        'tags_json': newTagsJson,
        'note': note,
        '_updated_at': nowMs,
      };
      final auditId = await _audit(
        action: 'update',
        entityType: 'todo',
        entityId: targetId,
        before: before,
        after: after,
      );
      return AiToolResult(
        tool: spec.name,
        entityType: 'todo',
        entityId: targetId,
        action: 'update',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        before: before,
        after: after,
      );
    });
  }

  // ---------- createDietEntry ----------
}
