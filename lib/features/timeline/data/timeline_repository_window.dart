part of 'timeline_repository.dart';

/// 时间轴窗口查询与跨模块条目映射（从主文件拆出）。
extension TimelineRepositoryWindow on TimelineRepository {
  Future<List<TimelineEntry>> loadWindowImpl({required String fromDate, String? toDate}) async {
    final txQuery = db.select(db.transactions)
      ..where((t) {
        Expression<bool> cond = t.deletedAt.isNull() & t.localDate.isBiggerOrEqualValue(fromDate);
        if (toDate != null) cond = cond & t.localDate.isSmallerOrEqualValue(toDate);
        return cond;
      });
    final jnQuery = db.select(db.journals)
      ..where((j) {
        Expression<bool> cond = j.deletedAt.isNull() & j.localDate.isBiggerOrEqualValue(fromDate);
        if (toDate != null) cond = cond & j.localDate.isSmallerOrEqualValue(toDate);
        return cond;
      });
    final fromMs = TimelineRepository._dateStartMs(fromDate);
    final toExclusiveMs = toDate == null ? null : TimelineRepository._dateStartMs(TimelineRepository._shiftDate(toDate, 1));
    final dietQuery = db.select(db.dietLogs)
      ..where((d) {
        Expression<bool> cond = d.deletedAt.isNull() & d.localDate.isBiggerOrEqualValue(fromDate);
        if (toDate != null) cond = cond & d.localDate.isSmallerOrEqualValue(toDate);
        return cond;
      });
    final exerciseQuery = db.select(db.exerciseLogs)
      ..where((e) {
        Expression<bool> cond = e.deletedAt.isNull() & e.localDate.isBiggerOrEqualValue(fromDate);
        if (toDate != null) cond = cond & e.localDate.isSmallerOrEqualValue(toDate);
        return cond;
      });
    final todoQuery = db.select(db.todos)
      ..where((t) {
        final dueIn = t.dueAt.isNotNull() & t.dueAt.isBiggerOrEqualValue(fromMs);
        final dueInWindow = toExclusiveMs == null ? dueIn : dueIn & t.dueAt.isSmallerThanValue(toExclusiveMs);
        final createdIn = t.dueAt.isNull() & t.createdAt.isBiggerOrEqualValue(fromMs);
        final createdInWindow = toExclusiveMs == null ? createdIn : createdIn & t.createdAt.isSmallerThanValue(toExclusiveMs);
        return t.deletedAt.isNull() & (dueInWindow | createdInWindow);
      });
    // 6 个查询并行提交，减少 async 往返
    final results = await Future.wait([
      txQuery.get(),
      db.select(db.categories).get(),
      todoQuery.get(),
      jnQuery.get(),
      dietQuery.get(),
      exerciseQuery.get(),
    ]);
    final txns = results[0] as List<Transaction>;
    final cats = results[1] as List<Category>;
    final todos = results[2] as List<Todo>;
    final journals = results[3] as List<Journal>;
    final dietLogs = results[4] as List<DietLog>;
    final exerciseLogs = results[5] as List<ExerciseLog>;
    final catName = {for (final c in cats) c.id: c.name};
    final out = <TimelineEntry>[];
    for (final t in txns) {
      final tags = TagService.decode(t.tagsJson);
      final cat = t.categoryId != null ? catName[t.categoryId] : null;
      final title = t.subtype == 'credit_card_repayment'
          ? '信用卡还款'
          : (t.note != null && t.note!.isNotEmpty ? t.note! : (cat ?? '未分类'));
      final subParts = <String>[
        if (cat != null && t.subtype != 'credit_card_repayment') cat,
        TimelineRepository._kindLabel(t.kind),
        TimelineRepository._sourceLabel(t.source),
      ];
      out.add(TimelineEntry(
        type: 'transaction',
        id: t.id,
        title: title,
        subtitle: subParts.join(' · '),
        date: t.localDate,
        amountCents: t.amountCents,
        kind: t.kind,
        tags: tags,
        source: t.source,
      ));
    }
    for (final td in todos) {
      final ms = td.dueAt ?? td.createdAt;
      final date = localDate(DateTime.fromMillisecondsSinceEpoch(ms));
      if (date.compareTo(fromDate) < 0) continue;
      if (toDate != null && date.compareTo(toDate) > 0) continue;
      out.add(TimelineEntry(
        type: 'todo',
        id: td.id,
        title: td.title,
        subtitle: td.done ? '已完成' : '待办',
        date: date,
        done: td.done,
        tags: TagService.decode(td.tagsJson),
      ));
    }
    for (final j in journals) {
      final firstLine = j.content.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      out.add(TimelineEntry(
        type: 'journal',
        id: j.id,
        title: firstLine.isEmpty ? '日记' : firstLine,
        subtitle: '日记',
        date: j.localDate,
        tags: TagService.decode(j.tagsJson),
        source: j.source,
      ));
    }
    for (final d in dietLogs) {
      final parts = <String>[mealTypeLabel(d.mealType)];
      if (d.amountGrams != null) parts.add('${TimelineRepository._fmtNum(d.amountGrams!)}g');
      if (d.kcal != null) parts.add('约 ${d.kcal!.round()} 千卡');
      out.add(TimelineEntry(
        type: 'diet',
        id: d.id,
        title: d.foodName,
        subtitle: parts.join(' · '),
        date: d.localDate,
        tags: TagService.decode(d.tagsJson),
        source: d.source,
      ));
    }
    for (final e in exerciseLogs) {
      final parts = <String>['运动 ${e.durationMin} 分钟'];
      if (e.caloriesBurned != null) parts.add('约 ${e.caloriesBurned!.round()} 千卡');
      out.add(TimelineEntry(
        type: 'exercise',
        id: e.id,
        title: e.activityName,
        subtitle: parts.join(' · '),
        date: e.localDate,
        tags: TagService.decode(e.tagsJson),
        source: e.source,
      ));
    }
    out.sort((a, b) {
      final c = b.date.compareTo(a.date);
      if (c != 0) return c;
      return b.id.compareTo(a.id);
    });
    return out;
  }
}
