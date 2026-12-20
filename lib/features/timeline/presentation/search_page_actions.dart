part of 'search_page.dart';

/// 搜索页：关键词/语义检索查询、模式切换与结果打开（从页面拆出）。
extension SearchPageActions on _SearchPageState {
  Future<_Results> searchImpl(AppServices s, String q) async {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) {
      return const _Results(txns: [], todos: [], journals: [], diets: [], exercises: []);
    }
    final cats = await s.db.select(s.db.categories).get();
    final catName = {for (final c in cats) c.id: c.name};
    final txns = await (s.db.select(s.db.transactions)..where((t) => t.deletedAt.isNull())).get();
    final todos = await (s.db.select(s.db.todos)..where((t) => t.deletedAt.isNull())).get();
    final journals = await (s.db.select(s.db.journals)..where((j) => j.deletedAt.isNull())).get();
    final diets = await (s.db.select(s.db.dietLogs)..where((d) => d.deletedAt.isNull())).get();
    final exercises = await (s.db.select(s.db.exerciseLogs)..where((e) => e.deletedAt.isNull())).get();
    bool matchTxn(Transaction t) {
      final cat = t.categoryId != null ? (catName[t.categoryId] ?? '') : '';
      final tags = TagService.decode(t.tagsJson).join(' ');
      return (t.note ?? '').toLowerCase().contains(query) || cat.toLowerCase().contains(query) || tags.toLowerCase().contains(query) || Money.cents(t.amountCents).format().contains(query);
    }

    bool matchTodo(Todo t) =>
        t.title.toLowerCase().contains(query) ||
        (t.note ?? '').toLowerCase().contains(query) ||
        TagService.decode(t.tagsJson).join(' ').toLowerCase().contains(query);
    bool matchJournal(Journal j) =>
        j.content.toLowerCase().contains(query) || TagService.decode(j.tagsJson).join(' ').toLowerCase().contains(query);
    bool matchDiet(DietLog d) =>
        d.foodName.toLowerCase().contains(query) ||
        (d.note ?? '').toLowerCase().contains(query) ||
        TagService.decode(d.tagsJson).join(' ').toLowerCase().contains(query) ||
        mealTypeLabel(d.mealType).contains(query);
    bool matchExercise(ExerciseLog e) =>
        e.activityName.toLowerCase().contains(query) ||
        (e.note ?? '').toLowerCase().contains(query) ||
        TagService.decode(e.tagsJson).join(' ').toLowerCase().contains(query);
    return _Results(
      txns: txns.where(matchTxn).toList(),
      todos: todos.where(matchTodo).toList(),
      journals: journals.where(matchJournal).toList(),
      diets: diets.where(matchDiet).toList(),
      exercises: exercises.where(matchExercise).toList(),
    );
  }

  void runImpl(String q) {
    applyState(() {
      _query = q;
      if (_semanticMode) {
        _semanticFuture = q.trim().isEmpty ? Future.value(const <SemanticHit>[]) : _s!.semantic.search(q);
      } else {
        _keywordFuture = _search(_s!, q);
      }
    });
  }

  void switchModeImpl(bool semantic) {
    if (_semanticMode == semantic) return;
    applyState(() {
      _semanticMode = semantic;
      if (_query.trim().isNotEmpty) {
        if (semantic) {
          _semanticFuture = _s!.semantic.search(_query);
        } else {
          _keywordFuture = _search(_s!, _query);
        }
      }
    });
  }

  Future<void> openHitImpl(SemanticHit hit) async {
    switch (hit.entityType) {
      case 'transaction':
        context.push('/ledger/${hit.entityId}');
      case 'todo':
        context.push('/todo/${hit.entityId}/edit');
      case 'diet':
        context.push('/health/diet/edit/${hit.entityId}');
      case 'exercise':
        context.push('/health/exercise/edit/${hit.entityId}');
      default:
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(AppStrings.of(context).tr('日记片段')),
            content: Text(hit.chunkText),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppStrings.of(context).tr('关闭'))),
            ],
          ),
        );
    }
  }
}
