import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../health/domain/exercise_catalog.dart';
import '../../health/domain/food_catalog.dart';
import '../../health/domain/health_models.dart';
import '../../journal/data/journal_repository.dart';
import '../../ledger/data/ledger_repository.dart';
import '../../todo/data/todo_repository.dart';
import 'tools_registry.dart';

/// AI 工具调用被红线/白名单拒绝时抛出。
class AiToolViolation implements Exception {
  final String message;
  const AiToolViolation(this.message);
  @override
  String toString() => 'AI 工具拒绝：$message';
}

class AiToolResult {
  final String tool;
  final String entityType;
  final int entityId;
  final String action;
  final int auditId;
  final List<String> strippedFields;
  final List<String> appliedFields;
  final Map<String, dynamic>? before;
  final Map<String, dynamic>? after;

  const AiToolResult({
    required this.tool,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.auditId,
    required this.strippedFields,
    required this.appliedFields,
    this.before,
    this.after,
  });
}

/// AI 工具执行器（RFC-012/016/021）：
/// - 字段先按 tools_registry 白名单过滤（白名单外一律剥离并记录）
/// - 所有写入 + ai_audit_logs 同事务提交；副作用经统一 domain 仓储完成
/// - AI 不执行任何删除；回滚由用户在 UI 触发（见 AiAuditService）
class AiToolExecutor {
  final AppDatabase db;
  final Clock clock;
  final TagService tags;
  final LedgerRepository ledger;
  final TodoRepository todo;
  final JournalRepository journal;

  /// 事务提交后的钩子回调（如 enqueueEmbedding）；未接入 BGE 时可为空。
  final void Function(String tool, String hook, String entityType, int entityId)? onPostCommit;

  AiToolExecutor({
    required this.db,
    required this.clock,
    required this.tags,
    required this.ledger,
    required this.todo,
    required this.journal,
    this.onPostCommit,
  });

  Future<AiToolResult> execute(String toolName, Map<String, dynamic> rawArgs, {int? targetId}) async {
    final spec = aiToolByName(toolName);
    if (spec == null) throw AiToolViolation('未注册的工具：$toolName');
    if (spec.readOnly) throw AiToolViolation('$toolName 为只读工具，由独立检索层处理');
    final args = <String, dynamic>{};
    final stripped = <String>[];
    rawArgs.forEach((k, v) {
      if (aiFieldRejection(spec, k) == null) {
        args[k] = v;
      } else {
        stripped.add(k);
      }
    });
    AiToolResult result;
    switch (toolName) {
      case 'createTransaction':
        result = await _createTransaction(spec, args, stripped);
      case 'updateTransactionAmount':
        result = await _updateTransactionAmount(spec, args, stripped, targetId);
      case 'upsertBudget':
        result = await _upsertBudget(spec, args, stripped);
      case 'createJournal':
        result = await _createJournal(spec, args, stripped);
      case 'createTodo':
        result = await _createTodo(spec, args, stripped);
      case 'updateTodo':
        result = await _updateTodo(spec, args, stripped, targetId);
      case 'createDietEntry':
        result = await _createDietEntry(spec, args, stripped);
      case 'createExerciseEntry':
        result = await _createExerciseEntry(spec, args, stripped);
      default:
        throw AiToolViolation('未实现的工具：$toolName');
    }
    for (final hook in spec.postCommitHooks) {
      onPostCommit?.call(toolName, hook, result.entityType, result.entityId);
    }
    return result;
  }

  // ---------- createTransaction ----------

  Future<AiToolResult> _createTransaction(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final kind = a['kind']?.toString();
    if (kind != 'expense' && kind != 'income') {
      throw const AiToolViolation('createTransaction 仅支持 kind=expense/income（禁止 transfer）');
    }
    final amount = _requireInt(a, 'amount_cents');
    if (amount <= 0 || amount > Money.maxCents) throw const AiToolViolation('金额非法');
    var dateArg = a['local_date']?.toString().trim();
    if (dateArg != null && dateArg.isEmpty) dateArg = null;
    final occurred = _parseOccurred(a['occurred_at']);
    DateTime when;
    if (occurred != null) {
      when = occurred;
      if (dateArg != null && localDate(when) != dateArg) {
        throw const AiToolViolation('occurred_at 与 local_date 不一致');
      }
    } else if (dateArg != null) {
      try {
        final d = parseLocalDate(dateArg);
        when = DateTime(d.year, d.month, d.day, 12);
      } catch (_) {
        throw const AiToolViolation('local_date 格式应为 YYYY-MM-DD');
      }
    } else {
      throw const AiToolViolation('缺少 occurred_at / local_date');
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
        if (cat == null || cat.archivedAt != null) throw const AiToolViolation('分类不存在或已归档');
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

  Future<AiToolResult> _updateTransactionAmount(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) async {
    if (targetId == null) throw const AiToolViolation('缺少 target_id');
    final amount = _requireInt(a, 'amount_cents');
    if (amount <= 0 || amount > Money.maxCents) throw const AiToolViolation('金额非法');
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final txn = await ledger.getById(targetId);
      if (txn == null || txn.deletedAt != null) throw const AiToolViolation('流水不存在');
      if (txn.subtype == 'repayable') {
        throw const AiToolViolation('回本项金额不可由 AI 修改（RFC-007）');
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

  Future<AiToolResult> _upsertBudget(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final month = a['month']?.toString() ?? monthKey(clock.now());
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) throw const AiToolViolation('month 格式应为 YYYY-MM');
    final categoryId = _optionalInt(a, 'category_id') ?? 0;
    final limit = _requireInt(a, 'limit_cents');
    if (limit <= 0) throw const AiToolViolation('预算上限必须大于 0');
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

  Future<AiToolResult> _createJournal(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final content = a['content']?.toString();
    if (content == null || content.trim().isEmpty) throw const AiToolViolation('日记内容不能为空');
    final date = a['local_date']?.toString();
    if (date == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const AiToolViolation('local_date 格式应为 YYYY-MM-DD');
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

  Future<AiToolResult> _createTodo(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final title = a['title']?.toString().trim() ?? '';
    if (title.isEmpty) throw const AiToolViolation('标题不能为空');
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

  Future<AiToolResult> _updateTodo(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped, int? targetId) async {
    if (targetId == null) throw const AiToolViolation('缺少 target_id');
    final nowMs = clock.now().millisecondsSinceEpoch;
    return db.transaction(() async {
      final row = await (db.select(db.todos)..where((t) => t.id.equals(targetId))).getSingleOrNull();
      if (row == null || row.deletedAt != null) throw const AiToolViolation('待办不存在');
      final title = a.containsKey('title') ? (a['title']?.toString().trim() ?? '') : row.title;
      if (title.isEmpty) throw const AiToolViolation('标题不能为空');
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

  Future<AiToolResult> _createDietEntry(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final date = _parseHealthDate(a['local_date'], clock);
    final meal = a['meal_type']?.toString().trim() ?? '';
    if (!mealTypes.contains(meal)) throw const AiToolViolation('meal_type 必须为 breakfast/lunch/dinner/snack');
    final foodName = a['food_name']?.toString().trim() ?? '';
    if (foodName.isEmpty) throw const AiToolViolation('food_name 不能为空');
    final amount = _optionalDouble(a, 'amount_grams');
    if (amount != null && amount <= 0) throw const AiToolViolation('amount_grams 必须大于 0');
    var kcal = _optionalDouble(a, 'kcal');
    var protein = _optionalDouble(a, 'protein_g');
    var carbs = _optionalDouble(a, 'carbs_g');
    var fat = _optionalDouble(a, 'fat_g');
    _checkNonNegative(kcal, 'kcal');
    _checkNonNegative(protein, 'protein_g');
    _checkNonNegative(carbs, 'carbs_g');
    _checkNonNegative(fat, 'fat_g');
    int? foodId;
    FoodOption? food = findBuiltinFoodByName(foodName);
    if (food == null) {
      final row = await (db.select(db.foods)..where((f) => f.deletedAt.isNull() & f.name.equals(foodName))).getSingleOrNull();
      if (row != null) {
        foodId = row.id;
        food = FoodOption(
          id: row.id,
          name: row.name,
          brand: row.brand,
          category: '自定义',
          kcalPer100g: row.kcalPer100g,
          proteinPer100g: row.proteinPer100g,
          carbsPer100g: row.carbsPer100g,
          fatPer100g: row.fatPer100g,
          servingLabel: row.servingLabel,
          servingGrams: row.servingGrams,
        );
      }
    }
    if (amount != null && food != null) {
      kcal ??= food.kcalFor(amount);
      protein ??= food.proteinFor(amount);
      carbs ??= food.carbsFor(amount);
      fat ??= food.fatFor(amount);
    }
    final tagsList = _readTags(a['tags_json']);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final note = _optionalText(a['note']);
    return db.transaction(() async {
      final id = await db.into(db.dietLogs).insert(DietLogsCompanion.insert(
            localDate: date,
            mealType: meal,
            foodId: Value(foodId),
            foodName: foodName,
            amountGrams: Value(amount),
            kcal: Value(kcal),
            proteinG: Value(protein),
            carbsG: Value(carbs),
            fatG: Value(fat),
            note: Value(note),
            tagsJson: Value(TagService.encode(tagsList)),
            source: const Value('ai'),
            aiGenerated: const Value(true),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagsList);
      final after = {
        'local_date': date,
        'meal_type': meal,
        'food_name': foodName,
        'amount_grams': amount,
        'kcal': kcal,
        'protein_g': protein,
        'carbs_g': carbs,
        'fat_g': fat,
        'note': note,
        'tags_json': TagService.encode(tagsList),
        '_updated_at': nowMs,
      };
      final auditId = await _audit(action: 'create', entityType: 'diet', entityId: id, before: null, after: after);
      return AiToolResult(
        tool: spec.name,
        entityType: 'diet',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: after,
      );
    });
  }

  // ---------- createExerciseEntry ----------

  Future<AiToolResult> _createExerciseEntry(AiToolSpec spec, Map<String, dynamic> a, List<String> stripped) async {
    final date = _parseHealthDate(a['local_date'], clock);
    final name = a['activity_name']?.toString().trim() ?? '';
    if (name.isEmpty) throw const AiToolViolation('activity_name 不能为空');
    final duration = _requireInt(a, 'duration_min');
    if (duration <= 0 || duration > 1440) throw const AiToolViolation('duration_min 需在 1–1440 分钟之间');
    var met = _optionalDouble(a, 'met');
    _checkNonNegative(met, 'met');
    if (met != null && met <= 0) throw const AiToolViolation('met 必须大于 0');
    if (met != null && met > 30) throw const AiToolViolation('met 过高');
    var burned = _optionalDouble(a, 'calories_burned');
    _checkNonNegative(burned, 'calories_burned');
    final distance = _optionalDouble(a, 'distance_km');
    _checkNonNegative(distance, 'distance_km');
    final preset = exercisePresetByName(name);
    met ??= preset?.met ?? 4.0;
    if (burned == null) {
      double weight = 60;
      final row = await (db.select(db.appSettings)..where((s) => s.key.equals('health.weight_kg'))).getSingleOrNull();
      final parsed = row == null ? null : double.tryParse(row.value);
      if (parsed != null && parsed >= 20 && parsed <= 400) weight = parsed;
      burned = (estimateCaloriesBurned(met: met, weightKg: weight, minutes: duration) * 10).round() / 10;
    }
    final tagsList = _readTags(a['tags_json']);
    final nowMs = clock.now().millisecondsSinceEpoch;
    final note = _optionalText(a['note']);
    return db.transaction(() async {
      final id = await db.into(db.exerciseLogs).insert(ExerciseLogsCompanion.insert(
            localDate: date,
            activityName: name,
            category: Value(preset?.category),
            durationMin: duration,
            met: Value(met),
            caloriesBurned: Value(burned),
            distanceKm: Value(distance),
            note: Value(note),
            tagsJson: Value(TagService.encode(tagsList)),
            source: const Value('ai'),
            aiGenerated: const Value(true),
            createdAt: nowMs,
            updatedAt: nowMs,
          ));
      await tags.sync(tagsList);
      final after = {
        'local_date': date,
        'activity_name': name,
        'duration_min': duration,
        'met': met,
        'calories_burned': burned,
        'distance_km': distance,
        'note': note,
        'tags_json': TagService.encode(tagsList),
        '_updated_at': nowMs,
      };
      final auditId = await _audit(action: 'create', entityType: 'exercise', entityId: id, before: null, after: after);
      return AiToolResult(
        tool: spec.name,
        entityType: 'exercise',
        entityId: id,
        action: 'create',
        auditId: auditId,
        strippedFields: stripped,
        appliedFields: spec.allowedFields,
        after: after,
      );
    });
  }

  // ---------- helpers ----------

  Future<int> _audit({
    required String action,
    required String entityType,
    required int entityId,
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) {
    return db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
          actor: 'ai',
          action: action,
          entityType: entityType,
          entityId: entityId,
          beforeJson: Value(before == null ? null : jsonEncode(before)),
          afterJson: Value(after == null ? null : jsonEncode(after)),
          createdAt: clock.now().millisecondsSinceEpoch,
        ));
  }

  static int _requireInt(Map<String, dynamic> a, String key) {
    if (!a.containsKey(key)) throw AiToolViolation('缺少参数 $key');
    return _asInt(a[key], key);
  }

  static int? _optionalInt(Map<String, dynamic> a, String key) => a[key] == null ? null : _asInt(a[key], key);

  /// 兼容真实模型输出：接受毫秒整数、数字字符串、ISO 日期或日期时间字符串（RFC3339）；其余拒绝。
  static DateTime? _parseOccurred(dynamic v) {
    if (v == null) return null;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is double && v == v.roundToDouble()) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) {
      final s = v.trim();
      if (s.isEmpty) return null;
      final ms = int.tryParse(s);
      if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
      final iso = DateTime.tryParse(s);
      if (iso != null) return iso.isUtc ? iso.toLocal() : iso;
    }
    throw const AiToolViolation('occurred_at 必须为毫秒时间戳整数或 ISO 日期时间');
  }

  static int _asInt(dynamic v, String key) {
    if (v is int) return v;
    if (v is double && v == v.roundToDouble()) return v.toInt();
    throw AiToolViolation('$key 必须为整数');
  }

  static String _parseHealthDate(Object? v, Clock clock) {
    if (v == null || (v is String && v.trim().isEmpty)) return localDate(clock.now());
    final s = v.toString().trim();
    final parts = s.split('-');
    if (parts.length != 3) throw const AiToolViolation('local_date 必须为 YYYY-MM-DD');
    final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) throw const AiToolViolation('local_date 必须为 YYYY-MM-DD');
    final dt = DateTime(y, m, d);
    if (localDate(dt) != s) throw const AiToolViolation('local_date 非法');
    return s;
  }

  static double? _optionalDouble(Map<String, dynamic> a, String key) {
    final v = a[key];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) {
      final t = v.trim();
      if (t.isEmpty) return null;
      final d = double.tryParse(t);
      if (d != null) return d;
    }
    throw AiToolViolation('$key 必须为数字');
  }

  static String? _optionalText(Object? v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  static void _checkNonNegative(double? v, String key) {
    if (v != null && (v.isNaN || v.isInfinite || v < 0)) throw AiToolViolation('$key 不能为负数');
  }

  static List<String> _readTags(dynamic v) {
    if (v == null) return const [];
    if (v is List) {
      return [for (final e in v) e.toString().trim()].where((e) => e.isNotEmpty).toList();
    }
    if (v is String) {
      final t = v.trim();
      if (t.isEmpty) return const [];
      try {
        final d = jsonDecode(t);
        if (d is List) return [for (final e in d) e.toString().trim()].where((e) => e.isNotEmpty).toList();
      } catch (_) {}
      return t.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }
}
