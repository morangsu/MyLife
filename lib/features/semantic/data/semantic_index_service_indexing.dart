part of 'semantic_index_service.dart';

/// 语义索引服务：实体文本构建与索引/重建/统计（从主文件拆出）。
extension SemanticIndexIndexing on SemanticIndexService {
  Future<String> textForImpl(String entityType, int entityId) async {
    switch (entityType) {
      case 'transaction':
        final t = await (db.select(db.transactions)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (t == null || t.deletedAt != null) return '';
        String? cat;
        if (t.categoryId != null) {
          final c = await (db.select(db.categories)..where((x) => x.id.equals(t.categoryId!))).getSingleOrNull();
          cat = c?.name;
        }
        final tags = TagService.decode(t.tagsJson);
        final money = Money.cents(t.amountCents).format(symbol: true);
        final lines = <String>[
          if (cat != null) '分类：$cat',
          if (t.subtype == 'credit_card_repayment')
            '信用卡还款 $money'
          else if (t.kind == 'income')
            '收入 $money'
          else if (t.kind == 'expense')
            '支出 $money'
          else
            '转账 $money',
          if (t.note != null && t.note!.isNotEmpty) t.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${t.localDate}',
        ];
        return lines.join('\n');
      case 'journal':
        final j = await (db.select(db.journals)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (j == null || j.deletedAt != null) return '';
        final tags = TagService.decode(j.tagsJson);
        return [
          j.content,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${j.localDate}',
        ].join('\n');
      case 'todo':
        final x = await (db.select(db.todos)..where((t) => t.id.equals(entityId))).getSingleOrNull();
        if (x == null || x.deletedAt != null) return '';
        final tags = TagService.decode(x.tagsJson);
        return [
          x.title,
          if (x.note != null && x.note!.isNotEmpty) x.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
        ].join('\n');
      case 'diet':
        final d = await (db.select(db.dietLogs)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (d == null || d.deletedAt != null) return '';
        final tags = TagService.decode(d.tagsJson);
        return [
          '饮食：${mealTypeLabel(d.mealType)}',
          d.foodName,
          if (d.amountGrams != null) '份量：${d.amountGrams}g',
          if (d.kcal != null) '热量：约 ${d.kcal!.round()} 千卡',
          if (d.note != null && d.note!.isNotEmpty) d.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${d.localDate}',
        ].join('\n');
      case 'exercise':
        final e = await (db.select(db.exerciseLogs)..where((x) => x.id.equals(entityId))).getSingleOrNull();
        if (e == null || e.deletedAt != null) return '';
        final tags = TagService.decode(e.tagsJson);
        return [
          '运动：${e.activityName}',
          '时长：${e.durationMin} 分钟',
          if (e.caloriesBurned != null) '消耗：约 ${e.caloriesBurned!.round()} 千卡',
          if (e.distanceKm != null) '距离：${e.distanceKm} 公里',
          if (e.note != null && e.note!.isNotEmpty) e.note!,
          if (tags.isNotEmpty) '标签：${tags.join(' ')}',
          '日期：${e.localDate}',
        ].join('\n');
      default:
        return '';
    }
  }

  /// 索引/重索引单个实体；实体已删除或无文本 → 清理旧 embeddings 并返回 0。
  Future<int> indexEntityImpl(String entityType, int entityId) async {
    final text = await _textFor(entityType, entityId);
    final existing = await (db.select(db.embeddings)
          ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
        .get();
    if (text.trim().isEmpty) {
      if (existing.isNotEmpty) {
        await (db.delete(db.embeddings)
              ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
            .go();
      }
      return 0;
    }
    final chunks = chunkText(text);
    final existingByHash = {for (final e in existing) e.chunkHash: e};
    final rows = <EmbeddingsCompanion>[];
    for (final c in chunks) {
      final old = existingByHash[c.hash];
      final Uint8List bytes;
      if (old != null) {
        bytes = old.embedding;
      } else {
        // passage 侧不加查询指令前缀
        final vec = await embedder.embed(c.text);
        bytes = SemanticIndexService.f32ToBytes(vec);
      }
      rows.add(EmbeddingsCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        chunkHash: c.hash,
        chunkText: c.text,
        embedding: bytes,
        modelVersion: embedder.modelVersion,
        updatedAt: clock.now().millisecondsSinceEpoch,
      ));
    }
    await db.transaction(() async {
      await (db.delete(db.embeddings)
            ..where((e) => e.entityType.equals(entityType) & e.entityId.equals(entityId)))
          .go();
      for (final row in rows) {
        await db.into(db.embeddings).insert(row);
      }
    });
    return rows.length;
  }

  /// 全量重建索引（清空后重建所有活跃实体）。
  Future<int> reindexAllImpl() async {
    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    final todos = await (db.select(db.todos)..where((t) => t.deletedAt.isNull())).get();
    final journals = await (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get();
    final diets = await (db.select(db.dietLogs)..where((d) => d.deletedAt.isNull())).get();
    final exercises = await (db.select(db.exerciseLogs)..where((e) => e.deletedAt.isNull())).get();
    await db.delete(db.embeddings).go();
    var total = 0;
    for (final t in txns) {
      total += await indexEntity('transaction', t.id);
    }
    for (final t in todos) {
      total += await indexEntity('todo', t.id);
    }
    for (final j in journals) {
      total += await indexEntity('journal', j.id);
    }
    for (final d in diets) {
      total += await indexEntity('diet', d.id);
    }
    for (final e in exercises) {
      total += await indexEntity('exercise', e.id);
    }
    return total;
  }

  Future<int> countEmbeddingsImpl() async {
    final rows = await db.select(db.embeddings).get();
    return rows.length;
  }

  Future<int> countIndexableEntitiesImpl() async {
    final txns = await (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();
    final todos = await (db.select(db.todos)..where((t) => t.deletedAt.isNull())).get();
    final journals = await (db.select(db.journals)..where((j) => j.deletedAt.isNull())).get();
    final diets = await (db.select(db.dietLogs)..where((d) => d.deletedAt.isNull())).get();
    final exercises = await (db.select(db.exerciseLogs)..where((e) => e.deletedAt.isNull())).get();
    return txns.length + todos.length + journals.length + diets.length + exercises.length;
  }

  /// 语义检索：query 编码（加指令前缀）→ 活跃实体/类型/排除下推到 SQL → 余弦 → 每实体取最高分 chunk → Top-N。
  /// [entityTypes] 限定实体类型；[excludeKey] 形如 "transaction:12" 排除某实体。
}
