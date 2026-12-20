import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../app/perf_frames.dart';
import '../../../core/clock/clock.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/timeline_repository.dart';

export '../data/timeline_repository.dart' show TimelineEntry;

/// TL-01 首页时间轴：跨模块聚合（按 local_date 分组，混排账目/待办/日记），按标签筛选。
/// Round 39：仓库层按日期窗口分页；首屏只查最近 30 天 + 未来项，滚动到底/点击加载更早记录；
/// 派生标签/分组在数据或筛选变化时缓存，避免每次 build 重复全量过滤。
class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelineGroup {
  final String date;
  final List<TimelineEntry> entries;

  const _TimelineGroup(this.date, this.entries);
}

class _TimelinePageState extends State<TimelinePage> {
  AppServices? _s;
  final ScrollController _scroll = ScrollController();
  List<TimelineEntry> _entries = const [];
  Set<String> _dbTags = const {};
  bool _loadingInitial = true;
  bool _loadingOlder = false;
  bool _hasMore = false;
  String? _nextBeforeDate;
  String? _tag;
  Object? _error;
  int _generation = 0;
  bool _readyMarked = false;
  bool _skeletonMarked = false;

  // 派生缓存：只在数据/筛选变化时重算
  List<String> _allTags = const [];
  List<_TimelineGroup> _groups = const [];
  bool _filteredEmpty = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_refresh);
      _s = s;
      s.revision.addListener(_refresh);
      unawaited(_loadInitial(s));
    }
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_refresh);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() => unawaited(_loadInitial(_s!));

  void _onScroll() {
    if (_loadingOlder || !_hasMore || _nextBeforeDate == null || !_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 420) unawaited(_loadOlder());
  }

  Future<void> _loadInitial(AppServices s) async {
    final gen = ++_generation;
    StartupTrace.mark('timeline_load_start');
    // 首次加载（build 前调用）只赋值不 setState；刷新时保留已有列表，成功后再切换。
    if (_entries.isEmpty) {
      _loadingInitial = true;
      _loadingOlder = false;
      _error = null;
    } else if (mounted) {
      setState(() {
        _loadingOlder = false;
        _error = null;
      });
    }
    try {
      final data = await s.timeline.loadInitial();
      StartupTrace.mark('timeline_queries_done');
      if (!mounted || gen != _generation) return;
      setState(() {
        _entries = data.entries;
        _hasMore = data.hasMore;
        _nextBeforeDate = data.nextBeforeDate;
        _loadingInitial = false;
        _error = null;
        _rebuildDerived();
      });
      if (!_readyMarked) {
        _readyMarked = true;
        StartupTrace.mark('timeline_loaded');
        WidgetsBinding.instance.addPostFrameCallback((_) => StartupTrace.mark('timeline_painted'));
      }
      // 全量标签在首屏数据后异步补全，不阻塞首屏
      unawaited(_loadTags(s, gen));
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingInitial = false;
        _error = e;
      });
    }
  }

  Future<void> _loadTags(AppServices s, int gen) async {
    try {
      final tags = await s.timeline.loadAllTags();
      if (!mounted || gen != _generation) return;
      setState(() {
        _dbTags = tags;
        _rebuildDerived();
      });
    } catch (_) {
      // 标签全量扫描失败不影响时间轴主列表
    }
  }

  Future<void> _loadOlder() async {
    final s = _s;
    final before = _nextBeforeDate;
    if (s == null || _loadingOlder || !_hasMore || before == null) return;
    final gen = _generation;
    setState(() => _loadingOlder = true);
    try {
      final data = await s.timeline.loadOlder(beforeDate: before);
      if (!mounted || gen != _generation) return;
      setState(() {
        _loadingOlder = false;
        if (data.entries.isNotEmpty) {
          final seen = {for (final e in _entries) '${e.type}:${e.id}'};
          final merged = <TimelineEntry>[..._entries];
          for (final e in data.entries) {
            if (seen.add('${e.type}:${e.id}')) merged.add(e);
          }
          merged.sort((a, b) {
            final c = b.date.compareTo(a.date);
            if (c != 0) return c;
            return b.id.compareTo(a.id);
          });
          _entries = merged;
        }
        _hasMore = data.hasMore;
        _nextBeforeDate = data.nextBeforeDate;
        _rebuildDerived();
      });
    } catch (_) {
      if (mounted && gen == _generation) setState(() => _loadingOlder = false);
    }
  }

  void _selectTag(String? tag) {
    setState(() {
      _tag = tag;
      _rebuildDerived();
    });
  }

  void _retry() {
    final s = _s;
    if (s == null) return;
    setState(() {
      _loadingInitial = true;
      _error = null;
    });
    unawaited(_loadInitial(s));
  }

  void _rebuildDerived() {
    final allTags = <String>{for (final e in _entries) ...e.tags, ..._dbTags}.toList()..sort();
    _allTags = allTags;
    final filtered = _tag == null ? _entries : _entries.where((e) => e.tags.contains(_tag)).toList();
    final grouped = <String, List<TimelineEntry>>{};
    for (final e in filtered) {
      grouped.putIfAbsent(e.date, () => []).add(e);
    }
    final dates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    _groups = [for (final d in dates) _TimelineGroup(d, grouped[d]!)];
    _filteredEmpty = _groups.isEmpty && _entries.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: AppStrings.of(context).tr('时间轴'),
              subtitle: localDate(s.clock.now()),
              actions: [
                IconButton(
                  onPressed: () => context.push('/health'),
                  icon: const Icon(Icons.monitor_heart_outlined),
                  tooltip: AppStrings.of(context).tr('健康'),
                ),
                IconButton(
                  onPressed: () => context.push('/reminders'),
                  icon: const Icon(Icons.notifications_none),
                  tooltip: AppStrings.of(context).tr('提醒'),
                ),
                IconButton(
                  onPressed: () => context.push('/search'),
                  icon: const Icon(Icons.search),
                  tooltip: AppStrings.of(context).tr('搜索'),
                ),
                IconButton(
                  onPressed: () => context.push('/settings'),
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: AppStrings.of(context).tr('设置'),
                ),
              ],
            ),
            Expanded(child: _buildBody(t)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PaperTheme t) {
    if (_loadingInitial && _entries.isEmpty) {
      if (!_skeletonMarked) {
        _skeletonMarked = true;
        StartupTrace.mark('timeline_skeleton');
      }
      return const _TimelineSkeleton();
    }
    if (_entries.isEmpty) {
      if (_error != null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(AppStrings.of(context).tr('时间轴加载失败'), style: TextStyle(fontSize: 14, color: t.colors.danger)),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _retry, child: Text(AppStrings.of(context).tr('重试'))),
            ],
          ),
        );
      }
      return EmptyState(
        title: AppStrings.of(context).tr('今天还没有记录'),
        hint: AppStrings.of(context).tr('记一笔账、加一条待办或写一篇日记，都会出现在这里'),
        icon: Icons.timeline,
        action: FilledButton(
          onPressed: () => context.push('/ledger/new'),
          child: Text(AppStrings.of(context).tr('记一笔')),
        ),
      );
    }
    final hasTags = _allTags.isNotEmpty;
    final showEmptyFiltered = _filteredEmpty;
    final bodyCount = showEmptyFiltered ? 1 : _groups.length;
    final showFooter = _hasMore || _loadingOlder;
    final itemCount = (hasTags ? 1 : 0) + bodyCount + (showFooter ? 1 : 0);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        var i = index;
        if (hasTags) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PaperPill(
                    label: AppStrings.of(context).tr('全部'),
                    selected: _tag == null,
                    onTap: () => _selectTag(null),
                  ),
                  for (final tag in _allTags)
                    PaperPill(
                      label: tag,
                      icon: Icons.sell_outlined,
                      selected: _tag == tag,
                      onTap: () => _selectTag(tag),
                    ),
                ],
              ),
            );
          }
          i--;
        }
        if (i < bodyCount) {
          if (showEmptyFiltered) {
            return Padding(
              padding: const EdgeInsets.only(top: 40),
              child: EmptyState(
                title: _hasMore ? AppStrings.of(context).tr('已加载范围内没有该标签的记录') : AppStrings.of(context).tr('没有该标签的记录'),
                hint: _hasMore ? AppStrings.of(context).tr('点击下方「加载更早记录」继续查找') : null,
                icon: Icons.sell_outlined,
              ),
            );
          }
          final g = _groups[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
                child: Text(g.date, style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
              ),
              PaperCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(
                  children: [
                    for (final e in g.entries)
                      _TimelineRow(
                        entry: e,
                        onTap: () {
                          if (e.type == 'transaction') {
                            context.push('/ledger/${e.id}');
                          } else if (e.type == 'todo') {
                            context.push('/todo/${e.id}/edit');
                          } else if (e.type == 'diet') {
                            context.push('/health/diet/edit/${e.id}');
                          } else if (e.type == 'exercise') {
                            context.push('/health/exercise/edit/${e.id}');
                          } else {
                            context.push('/journal/${e.date}');
                          }
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: _loadingOlder
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                : TextButton.icon(
                    onPressed: () => unawaited(_loadOlder()),
                    icon: const Icon(Icons.expand_more),
                    label: Text(AppStrings.of(context).tr('加载更早记录')),
                  ),
          ),
        );
      },
    );
  }
}

/// 首屏骨架：静态占位、无动画/无图片，只构建少量卡片，避免加载瞬间空白或转圈。
class _TimelineSkeleton extends StatelessWidget {
  const _TimelineSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final block = t.colors.surface2;
    return ListView.builder(
      key: const ValueKey('timeline_skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 120),
      itemCount: 5,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PaperCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (i == 0) ...[
                Container(width: 64, height: 12, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(6))),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Container(width: 36, height: 36, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(12))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(width: i.isEven ? 160 : 120, height: 13, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(6))),
                        const SizedBox(height: 8),
                        Container(width: 96, height: 10, decoration: BoxDecoration(color: t.colors.border, borderRadius: BorderRadius.circular(5))),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, required this.onTap});

  final TimelineEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final IconData icon;
    switch (entry.type) {
      case 'todo':
        icon = entry.done ? Icons.check_box : Icons.check_box_outline_blank;
      case 'journal':
        icon = Icons.menu_book_outlined;
      case 'diet':
        icon = Icons.restaurant_outlined;
      case 'exercise':
        icon = Icons.directions_run_outlined;
      default:
        icon = Icons.account_balance_wallet_outlined;
    }
    String? amountText;
    Color? amountColor;
    if (entry.amountCents != null) {
      final money = Money.cents(entry.amountCents!);
      if (entry.kind == 'expense') {
        amountText = '-${money.format()}';
        amountColor = t.colors.text;
      } else if (entry.kind == 'income') {
        amountText = '+${money.format()}';
        amountColor = t.colors.success;
      } else {
        amountText = money.format();
        amountColor = t.colors.text3;
      }
    }
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: t.colors.surface2, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 18, color: t.colors.text2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text),
                  ),
                  const SizedBox(height: 2),
                  Text(entry.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                ],
              ),
            ),
            if (amountText != null) MoneyText(amountText, size: 14, color: amountColor),
          ],
        ),
      ),
    );
  }
}
