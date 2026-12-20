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

part 'timeline_page_actions.dart';
part 'timeline_page_sections.dart';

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

  void applyState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void _refresh() => TimelinePageActions(this).refreshImpl();
  void _onScroll() => TimelinePageActions(this).onScrollImpl();
  Future<void> _loadInitial(AppServices s) => TimelinePageActions(this).loadInitialImpl(s);
  Future<void> _loadTags(AppServices s, int gen) => TimelinePageActions(this).loadTagsImpl(s, gen);
  Future<void> _loadOlder() => TimelinePageActions(this).loadOlderImpl();
  void _selectTag(String? tag) => TimelinePageActions(this).selectTagImpl(tag);
  void _retry() => TimelinePageActions(this).retryImpl();
  void _rebuildDerived() => TimelinePageActions(this).rebuildDerivedImpl();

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

  Widget _buildBody(PaperTheme t) => TimelinePageSections(this).buildBodyImpl(t);
}
