part of 'ledger_page.dart';

/// 记账首页：刷新、月份切换与总览加载等状态动作（从页面拆出）。
extension LedgerPageActions on _LedgerPageState {
  void refreshImpl() {
    if (mounted) {
      applyState(() {
        _overviewMonth = null;
        _overviewFuture = null;
      });
    }
  }

  void shiftMonthImpl(int delta) {
    applyState(() {
      final m = _month!;
      _month = DateTime(m.year, m.month + delta);
    });
  }

  Future<_LedgerOverview> overviewForImpl(String month) {
    if (_overviewMonth == month && _overviewFuture != null) return _overviewFuture!;
    _overviewMonth = month;
    final f = _loadOverview(month);
    _overviewFuture = f;
    return f;
  }

  Future<_LedgerOverview> loadOverviewImpl(String month) async {
    final s = _s!;
    final summary = await s.ledger.summaryForMonth(month);
    final hist = await s.ledger.budgetHistory(month, months: 1);
    final budget = hist.isEmpty ? null : hist.first;
    final subs = await s.subscriptions.watchAll().first;
    final subStats = SubscriptionRepository.computeStats(subs, now: s.clock.now());
    final ins = await InsuranceRepository(db: s.db, clock: s.clock, ledger: s.ledger).watchAll().first;
    final monthIns = ins.where((v) => v.localDate.startsWith('$month-')).toList();
    final insCents = monthIns.fold<int>(0, (a, v) => a + v.amountCents);
    return _LedgerOverview(
      summary: summary,
      budget: budget,
      subscriptionCount: subStats.activeCount,
      subscriptionMonthlyCents: subStats.monthlyCents,
      insuranceCount: monthIns.length,
      insuranceCents: insCents,
    );
  }
}
