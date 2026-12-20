import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../../core/tags/tag_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../../health/domain/health_models.dart';
import '../../semantic/domain/embedder.dart';

/// TL-03 / TL-04 全局搜索：关键词搜索与语义检索（BGE 端侧向量，M1b）。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  AppServices? _s;
  Future<_Results>? _keywordFuture;
  Future<List<SemanticHit>>? _semanticFuture;
  String _query = '';
  bool _semanticMode = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _s ??= context.services;
  }

  Future<_Results> _search(AppServices s, String q) async {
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

  void _run(String q) {
    setState(() {
      _query = q;
      if (_semanticMode) {
        _semanticFuture = q.trim().isEmpty ? Future.value(const <SemanticHit>[]) : _s!.semantic.search(q);
      } else {
        _keywordFuture = _search(_s!, q);
      }
    });
  }

  void _switchMode(bool semantic) {
    if (_semanticMode == semantic) return;
    setState(() {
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

  Future<void> _openHit(SemanticHit hit) async {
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

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('全局搜索'), showBack: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: _run,
                decoration: InputDecoration(
                  hintText: _semanticMode ? AppStrings.of(context).tr('用自然语言描述要查找的记录…') : AppStrings.of(context).tr('搜索账目、待办、日记、饮食、运动…'),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: IconButton(
                    onPressed: () {
                      _ctrl.clear();
                      _run('');
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                children: [
                  PaperPill(label: AppStrings.of(context).tr('关键词'), selected: !_semanticMode, onTap: () => _switchMode(false)),
                  PaperPill(label: AppStrings.of(context).tr('语义检索'), icon: Icons.auto_awesome_outlined, selected: _semanticMode, onTap: () => _switchMode(true)),
                  PaperPill(label: AppStrings.of(context).tr('语索引管理'), icon: Icons.tune, onTap: () => context.push('/semantic')),
                  PaperPill(label: AppStrings.of(context).tr('标签管理'), icon: Icons.sell_outlined, onTap: () => context.push('/tags')),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _query.trim().isEmpty
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final tag in [AppStrings.of(context).tr('餐饮'), AppStrings.of(context).tr('房租'), AppStrings.of(context).tr('日常')])
                              PaperPill(label: tag, onTap: () {
                                _ctrl.text = tag;
                                _run(tag);
                              }),
                          ],
                        ),
                        const SizedBox(height: 12),
                        PaperCard(
                          color: t.colors.accentSoft,
                          child: Text(
                            _semanticMode
                                ? AppStrings.of(context).tr('语义检索：BGE-small-zh-v1.5 端侧编码（内置模型），按语义相似度召回账目/待办/日记片段；无需精确关键词。')
                                : AppStrings.of(context).tr('关键词搜索：按备注、分类、标签、金额、待办标题、日记正文匹配。'),
                            style: TextStyle(fontSize: 12, color: t.colors.accentStrong),
                          ),
                        ),
                      ],
                    )
                  : (_semanticMode ? _buildSemantic() : _buildKeyword()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeyword() {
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

  Widget _buildSemantic() {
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
