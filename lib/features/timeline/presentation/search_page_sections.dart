part of 'search_page.dart';

/// 搜索页：关键词与语义结果区构建（从页面拆出）。
extension SearchPageSections on _SearchPageState {
  Widget buildKeywordImpl() {
    final t = PaperTheme.of(context);
    return FutureBuilder<_Results>(
      future: _keywordFuture,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final r = snap.data!;
        if (r.txns.isEmpty && r.todos.isEmpty && r.journals.isEmpty && r.diets.isEmpty && r.exercises.isEmpty) {
          return EmptyState(title: AppStrings.of(context).tr('没有找到'), hint: AppStrings.of(context).tr('试试换个关键词'), icon: Icons.search_off);
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          children: [
            if (r.txns.isNotEmpty) ...[
              Text(AppStrings.of(context).tr('记账'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in r.txns)
                PaperCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => context.push('/ledger/${x.id}'),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.note ?? AppStrings.of(context).tr('未分类'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            Text('${x.localDate} · ${TagService.decode(x.tagsJson).map((e) => '#$e').join(' ')}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      ),
                      MoneyText(Money.cents(x.amountCents).format(), size: 13),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (r.todos.isNotEmpty) ...[
              Text(AppStrings.of(context).tr('待办'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in r.todos)
                PaperCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => context.push('/todo/${x.id}/edit'),
                  child: Row(
                    children: [
                      Icon(x.done ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: t.colors.text3),
                      const SizedBox(width: 8),
                      Expanded(child: Text(x.title, style: TextStyle(fontSize: 14, color: t.colors.text))),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (r.journals.isNotEmpty) ...[
              Text(AppStrings.of(context).tr('日记'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in r.journals)
                PaperCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => context.push('/journal/${x.localDate}'),
                  child: Row(
                    children: [
                      Icon(Icons.menu_book_outlined, size: 18, color: t.colors.text3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.localDate, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.colors.text)),
                            Text(x.content, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (r.diets.isNotEmpty) ...[
              Text(AppStrings.of(context).tr('饮食'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in r.diets)
                PaperCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => context.push('/health/diet/edit/${x.id}'),
                  child: Row(
                    children: [
                      Icon(Icons.restaurant_outlined, size: 18, color: t.colors.text3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.foodName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            Text('${x.localDate} · ${mealTypeLabel(x.mealType)}${x.kcal == null ? '' : ' · 约 ${x.kcal!.round()} 千卡'}${(x.note ?? '').isEmpty ? '' : ' · ${x.note}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (r.exercises.isNotEmpty) ...[
              Text(AppStrings.of(context).tr('运动'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final x in r.exercises)
                PaperCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  onTap: () => context.push('/health/exercise/edit/${x.id}'),
                  child: Row(
                    children: [
                      Icon(Icons.directions_run_outlined, size: 18, color: t.colors.text3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.activityName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                            Text('${x.localDate} · ${x.durationMin} 分钟${x.caloriesBurned == null ? '' : ' · 约 ${x.caloriesBurned!.round()} 千卡'}${(x.note ?? '').isEmpty ? '' : ' · ${x.note}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget buildSemanticImpl() {
    final t = PaperTheme.of(context);
    return FutureBuilder<List<SemanticHit>>(
      future: _semanticFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return EmptyState(
            title: AppStrings.of(context).tr('语义检索不可用'),
            hint: '${AppStrings.of(context).tr('请确认内置模型已打包且在真机运行，或先在“语义索引”页重建索引。错误：')}${snap.error}',
            icon: Icons.error_outline,
          );
        }
        final hits = snap.data ?? const <SemanticHit>[];
        if (hits.isEmpty) {
          return EmptyState(
            title: AppStrings.of(context).tr('没有找到语义相关记录'),
            hint: AppStrings.of(context).tr('试试换个说法，或先到“语义索引”重建索引'),
            icon: Icons.search_off,
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          itemCount: hits.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final h = hits[i];
            final label = switch (h.entityType) {
              'transaction' => AppStrings.of(context).tr('账目'),
              'todo' => AppStrings.of(context).tr('待办'),
              'journal' => AppStrings.of(context).tr('日记'),
              'diet' => AppStrings.of(context).tr('饮食'),
              'exercise' => AppStrings.of(context).tr('运动'),
              _ => AppStrings.of(context).tr('记录'),
            };
            return PaperCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: () => _openHit(h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PaperBadge(label: label, kind: BadgeKind.accent),
                      const SizedBox(width: 6),
                      Text('#${h.entityId}', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                      const Spacer(),
                      PaperBadge(label: h.score.toStringAsFixed(2)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(h.chunkText, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.colors.text2)),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _Results {
  final List<Transaction> txns;
  final List<Todo> todos;
  final List<Journal> journals;
  final List<DietLog> diets;
  final List<ExerciseLog> exercises;

  const _Results({required this.txns, required this.todos, required this.journals, required this.diets, required this.exercises});
}
