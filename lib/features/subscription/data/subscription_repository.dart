import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../ledger/data/ledger_repository.dart';

class SubscriptionView {
  final int transactionId;
  final String billingCycle;
  final int? nextBillingAt;
  final bool autoRenew;
  final int? remindSentAt;
  final String status;
  final int amountCents;
  final String localDate;
  final int? categoryId;
  final String tagsJson;
  final String? note;

  const SubscriptionView({
    required this.transactionId,
    required this.billingCycle,
    required this.nextBillingAt,
    required this.autoRenew,
    required this.remindSentAt,
    required this.status,
    required this.amountCents,
    required this.localDate,
    required this.categoryId,
    required this.tagsJson,
    required this.note,
  });

  String get name => note != null && note!.isNotEmpty ? note! : '订阅';
}

/// 订阅统计（优化 3）：活跃订阅数、月均/年化成本、周期分布、分类年化与最近一次扣费。
class SubscriptionStats {
  final int activeCount;
  final int monthlyCents;
  final int yearlyCents;
  final Map<String, int> cycleCounts;
  final Map<int, int> categoryYearlyCents;
  final SubscriptionView? nextDue;
  final int nextDueDays;

  const SubscriptionStats({
    required this.activeCount,
    required this.monthlyCents,
    required this.yearlyCents,
    required this.cycleCounts,
    required this.categoryYearlyCents,
    required this.nextDue,
    required this.nextDueDays,
  });
}

/// 订阅子类型（§5.2 P0-4 / §6.8）：到期仅提醒，绝不自动落账；只有用户确认续费才生成新的支出流水并推进下次扣费日。
class SubscriptionRepository {
  final AppDatabase db;
  final Clock clock;
  final LedgerRepository ledger;

  SubscriptionRepository({required this.db, required this.clock, required this.ledger});

  static const List<String> cycles = ['weekly', 'monthly', 'quarterly', 'yearly'];

  /// 单个订阅折合年化金额（分）：周×52、月×12、季×4、年×1；未知周期按年计。
  static int yearlyCentsFor(String cycle, int amountCents) {
    switch (cycle) {
      case 'weekly':
        return amountCents * 52;
      case 'monthly':
        return amountCents * 12;
      case 'quarterly':
        return amountCents * 4;
      case 'yearly':
        return amountCents;
      default:
        return amountCents;
    }
  }

  /// 纯函数统计（供页面与单测）：仅 active 计入；最近扣费取 nextBillingAt 最早者。
  static SubscriptionStats computeStats(List<SubscriptionView> views, {required DateTime now}) {
    var activeCount = 0;
    var yearlyCents = 0;
    final cycleCounts = <String, int>{};
    final categoryYearly = <int, int>{};
    SubscriptionView? nextDue;
    int? nextMs;
    final today = DateTime(now.year, now.month, now.day);
    for (final v in views) {
      if (v.status != 'active') continue;
      activeCount++;
      final y = yearlyCentsFor(v.billingCycle, v.amountCents);
      yearlyCents += y;
      cycleCounts[v.billingCycle] = (cycleCounts[v.billingCycle] ?? 0) + 1;
      final key = v.categoryId ?? 0;
      categoryYearly[key] = (categoryYearly[key] ?? 0) + y;
      if (v.nextBillingAt != null && (nextMs == null || v.nextBillingAt! < nextMs)) {
        nextMs = v.nextBillingAt!;
        nextDue = v;
      }
    }
    var nextDueDays = -1;
    if (nextDue != null) {
      final due = DateTime.fromMillisecondsSinceEpoch(nextDue.nextBillingAt!);
      nextDueDays = DateTime(due.year, due.month, due.day).difference(today).inDays;
    }
    return SubscriptionStats(
      activeCount: activeCount,
      monthlyCents: (yearlyCents / 12).round(),
      yearlyCents: yearlyCents,
      cycleCounts: cycleCounts,
      categoryYearlyCents: categoryYearly,
      nextDue: nextDue,
      nextDueDays: nextDueDays,
    );
  }

  Stream<List<SubscriptionView>> watchAll() {
    final stream = db.customSelect(
      '''
      SELECT s.transaction_id, s.billing_cycle, s.next_billing_at, s.auto_renew, s.remind_sent_at,
             s.status, t.amount_cents, t.local_date, t.category_id, t.tags_json, t.note
      FROM subscriptions s
      JOIN transactions t ON t.id = s.transaction_id
      WHERE t.deleted_at IS NULL
      ORDER BY s.transaction_id DESC
      ''',
      readsFrom: {db.subscriptions, db.transactions},
    );
    return stream.watch().map((rows) => [
          for (final r in rows)
            SubscriptionView(
              transactionId: r.read<int>('transaction_id'),
              billingCycle: r.read<String>('billing_cycle'),
              nextBillingAt: r.readNullable<int>('next_billing_at'),
              autoRenew: r.read<int>('auto_renew') != 0,
              remindSentAt: r.readNullable<int>('remind_sent_at'),
              status: r.read<String>('status'),
              amountCents: r.read<int>('amount_cents'),
              localDate: r.read<String>('local_date'),
              categoryId: r.readNullable<int>('category_id'),
              tagsJson: r.read<String>('tags_json'),
              note: r.readNullable<String>('note'),
            ),
        ]);
  }

  Future<SubscriptionView?> getView(int transactionId) async {
    final rows = await db.customSelect(
      '''
      SELECT s.transaction_id, s.billing_cycle, s.next_billing_at, s.auto_renew, s.remind_sent_at,
             s.status, t.amount_cents, t.local_date, t.category_id, t.tags_json, t.note
      FROM subscriptions s
      JOIN transactions t ON t.id = s.transaction_id
      WHERE s.transaction_id = ? AND t.deleted_at IS NULL
      ''',
      variables: [Variable<int>(transactionId)],
      readsFrom: {db.subscriptions, db.transactions},
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return SubscriptionView(
      transactionId: r.read<int>('transaction_id'),
      billingCycle: r.read<String>('billing_cycle'),
      nextBillingAt: r.readNullable<int>('next_billing_at'),
      autoRenew: r.read<int>('auto_renew') != 0,
      remindSentAt: r.readNullable<int>('remind_sent_at'),
      status: r.read<String>('status'),
      amountCents: r.read<int>('amount_cents'),
      localDate: r.read<String>('local_date'),
      categoryId: r.readNullable<int>('category_id'),
      tagsJson: r.read<String>('tags_json'),
      note: r.readNullable<String>('note'),
    );
  }

  /// 新建订阅：写一条 expense/subtype=subscription 流水（1:1 附属表），并登记周期与下次扣费日。
  Future<int> create({
    required int amountCents,
    required String billingCycle,
    required DateTime nextBillingAt,
    String? note,
    int? categoryId,
    List<String> tags = const [],
    bool autoRenew = true,
    DateTime? occurredAt,
  }) async {
    if (!cycles.contains(billingCycle)) throw ArgumentError('billing_cycle 不合法');
    if (amountCents <= 0) throw ArgumentError('金额必须大于 0');
    Money.cents(amountCents);
    return db.transaction(() async {
      final txnId = await ledger.createTransaction(
        kind: 'expense',
        subtype: 'subscription',
        amountCents: amountCents,
        occurredAt: occurredAt ?? clock.now(),
        categoryId: categoryId,
        tags: tags,
        note: note,
      );
      await db.into(db.subscriptions).insert(SubscriptionsCompanion.insert(
            transactionId: Value(txnId),
            billingCycle: billingCycle,
            nextBillingAt: Value(nextBillingAt.millisecondsSinceEpoch),
            autoRenew: Value(autoRenew),
          ));
      return txnId;
    });
  }

  /// 用户确认续费：生成一条新的 expense/subtype=subscription 流水（同金额/分类/备注/标签），
  /// 并按周期推进原订阅的 next_billing_at（RFC-003 clamp）、重置 remind_sent_at=NULL 以便下次再提醒。
  Future<int> renew(int transactionId) async {
    return db.transaction(() async {
      final view = await getView(transactionId);
      if (view == null) throw StateError('订阅不存在或已删除');
      if (view.status != 'active') throw StateError('已取消的订阅不可续费');
      final anchor = view.nextBillingAt != null
          ? DateTime.fromMillisecondsSinceEpoch(view.nextBillingAt!)
          : clock.now();
      final next = nextBilling(anchor, view.billingCycle);
      final newTxnId = await ledger.createTransaction(
        kind: 'expense',
        subtype: 'subscription',
        amountCents: view.amountCents,
        occurredAt: clock.now(),
        categoryId: view.categoryId,
        tags: _decodeTags(view.tagsJson),
        note: view.note,
      );
      await (db.update(db.subscriptions)..where((s) => s.transactionId.equals(transactionId)))
          .write(SubscriptionsCompanion(
        nextBillingAt: Value(next.millisecondsSinceEpoch),
        remindSentAt: const Value(null),
      ));
      return newTxnId;
    });
  }

  /// 取消订阅（状态置 cancelled；不删除流水）。
  Future<void> cancel(int transactionId) async {
    await (db.update(db.subscriptions)..where((s) => s.transactionId.equals(transactionId)))
        .write(const SubscriptionsCompanion(status: Value('cancelled')));
  }

  static List<String> _decodeTags(String json) {
    final t = json.trim();
    if (t.isEmpty || t == '[]') return const [];
    try {
      final d = jsonDecode(t);
      if (d is List) return [for (final e in d) e.toString()];
    } catch (_) {}
    return const [];
  }
}
