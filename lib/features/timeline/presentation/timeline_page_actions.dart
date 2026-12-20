part of 'timeline_page.dart';

/// 时间轴页：刷新、滚动加载、初始/更多加载、标签筛选等状态动作（从页面拆出）。
extension TimelinePageActions on _TimelinePageState {
  void refreshImpl() => unawaited(_loadInitial(_s!));

  void onScrollImpl() {
    if (_loadingOlder || !_hasMore || _nextBeforeDate == null || !_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 420) unawaited(_loadOlder());
  }

  Future<void> loadInitialImpl(AppServices s) async {
    final gen = ++_generation;
    StartupTrace.mark('timeline_load_start');
    // 首次加载（build 前调用）只赋值不 setState；刷新时保留已有列表，成功后再切换。
    if (_entries.isEmpty) {
      _loadingInitial = true;
      _loadingOlder = false;
      _error = null;
    } else if (mounted) {
      applyState(() {
        _loadingOlder = false;
        _error = null;
      });
    }
    try {
      final data = await s.timeline.loadInitial();
      StartupTrace.mark('timeline_queries_done');
      if (!mounted || gen != _generation) return;
      applyState(() {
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
      applyState(() {
        _loadingInitial = false;
        _error = e;
      });
    }
  }

  Future<void> loadTagsImpl(AppServices s, int gen) async {
    try {
      final tags = await s.timeline.loadAllTags();
      if (!mounted || gen != _generation) return;
      applyState(() {
        _dbTags = tags;
        _rebuildDerived();
      });
    } catch (_) {
      // 标签全量扫描失败不影响时间轴主列表
    }
  }

  Future<void> loadOlderImpl() async {
    final s = _s;
    final before = _nextBeforeDate;
    if (s == null || _loadingOlder || !_hasMore || before == null) return;
    final gen = _generation;
    applyState(() => _loadingOlder = true);
    try {
      final data = await s.timeline.loadOlder(beforeDate: before);
      if (!mounted || gen != _generation) return;
      applyState(() {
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
      if (mounted && gen == _generation) applyState(() => _loadingOlder = false);
    }
  }

  void selectTagImpl(String? tag) {
    applyState(() {
      _tag = tag;
      _rebuildDerived();
    });
  }

  void retryImpl() {
    final s = _s;
    if (s == null) return;
    applyState(() {
      _loadingInitial = true;
      _error = null;
    });
    unawaited(_loadInitial(s));
  }

  void rebuildDerivedImpl() {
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
}
