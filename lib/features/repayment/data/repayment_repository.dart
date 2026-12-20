import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../domain/amortization.dart';

/// 回本列表/详情视图行（join 流水与回本项 + 打卡次数）。
class RepayableView {
  final int transactionId;
  final String mode;
  final int? expectedUses;
  final int? expectedMonths;
  final String startDate;
  final String status;
  final int amountCents;
  final String localDate;
  final String? note;
  final int usedCount;

  const RepayableView({
    required this.transactionId,
    required this.mode,
    required this.expectedUses,
    required this.expectedMonths,
    required this.startDate,
    required this.status,
    required this.amountCents,
    required this.localDate,
    required this.note,
    required this.usedCount,
  });

  int get periods => mode == 'by_uses' ? (expectedUses ?? 1) : (expectedMonths ?? 1);

  RepaymentProgress progress(DateTime now) {
    final k = repaymentCompletedUnits(
      mode: mode,
      expectedUses: expectedUses,
      expectedMonths: expectedMonths,
      startDate: startDate,
      usedCount: usedCount,
      now: now,
    );
    return RepaymentProgress(
      totalCents: amountCents,
      periods: periods,
      completedUnits: k,
    );
  }
}

class RepaymentRepository {
  final AppDatabase db;
  final Clock clock;

  RepaymentRepository(this.db, this.clock);

  Stream<List<RepayableView>> watchAll() {
    final stream = db.customSelect(
      '''
      SELECT r.transaction_id, r.amortize_mode, r.expected_uses, r.expected_months,
             r.start_date, r.status, t.amount_cents, t.local_date, t.note,
             (SELECT COUNT(*) FROM usage_logs u WHERE u.transaction_id = r.transaction_id) AS used_count
      FROM repayable_items r
      JOIN transactions t ON t.id = r.transaction_id
      WHERE t.deleted_at IS NULL
      ORDER BY r.transaction_id DESC
      ''',
      readsFrom: {db.repayableItems, db.transactions, db.usageLogs},
    );
    return stream.watch().map((rows) => [
          for (final r in rows)
            RepayableView(
              transactionId: r.read<int>('transaction_id'),
              mode: r.read<String>('amortize_mode'),
              expectedUses: r.readNullable<int>('expected_uses'),
              expectedMonths: r.readNullable<int>('expected_months'),
              startDate: r.read<String>('start_date'),
              status: r.read<String>('status'),
              amountCents: r.read<int>('amount_cents'),
              localDate: r.read<String>('local_date'),
              note: r.readNullable<String>('note'),
              usedCount: r.read<int>('used_count'),
            ),
        ]);
  }

  Future<RepayableItem?> getItem(int transactionId) async {
    return (db.select(db.repayableItems)..where((r) => r.transactionId.equals(transactionId)))
        .getSingleOrNull();
  }

  /// 新建回本项（1:1 关联一笔 expense，不复制金额）。
  Future<void> create({
    required int transactionId,
    required String mode,
    int? expectedUses,
    int? expectedMonths,
    required String startDate,
  }) async {
    if (mode != 'by_uses' && mode != 'by_time') throw ArgumentError('摊薄模式不合法');
    if (mode == 'by_uses' && (expectedUses == null || expectedUses < 1)) {
      throw ArgumentError('预计使用次数需 ≥1');
    }
    if (mode == 'by_time' && (expectedMonths == null || expectedMonths < 1)) {
      throw ArgumentError('预计使用月份需 ≥1');
    }
    await db.transaction(() async {
      final txn = await (db.select(db.transactions)..where((t) => t.id.equals(transactionId))).getSingleOrNull();
      if (txn == null || txn.deletedAt != null) throw StateError('关联支出不存在');
      if (txn.kind != 'expense') throw StateError('回本项必须关联支出');
      final exists = await getItem(transactionId);
      if (exists != null) throw StateError('该支出已是回本项');
      await db.into(db.repayableItems).insert(RepayableItemsCompanion.insert(
            transactionId: Value(transactionId),
            amortizeMode: mode,
            expectedUses: Value(expectedUses),
            expectedMonths: Value(expectedMonths),
            startDate: startDate,
          ));
      await (db.update(db.transactions)..where((t) => t.id.equals(transactionId)))
          .write(TransactionsCompanion(subtype: Value('repayable'), updatedAt: Value(clock.now().millisecondsSinceEpoch)));
    });
  }

  /// 打卡：写 usage_logs；达到 N 次置 done，金额封顶 A（S(k) 派生自动封顶）。
  Future<void> checkIn(int transactionId, {String? note}) async {
    await db.transaction(() async {
      final item = await getItem(transactionId);
      if (item == null) throw StateError('回本项不存在');
      if (item.status != 'active') throw StateError('仅进行中的回本项可打卡');
      final nowMs = clock.now().millisecondsSinceEpoch;
      await db.into(db.usageLogs).insert(UsageLogsCompanion.insert(
            transactionId: transactionId,
            usedAt: nowMs,
            note: Value(note),
          ));
      if (item.amortizeMode == 'by_uses') {
        final count = await usedCount(transactionId);
        final n = item.expectedUses ?? 1;
        if (count >= n) {
          await (db.update(db.repayableItems)..where((r) => r.transactionId.equals(transactionId)))
              .write(const RepayableItemsCompanion(status: Value('done')));
        }
      }
    });
  }

  Future<int> usedCount(int transactionId) async {
    final rows = await (db.select(db.usageLogs)..where((u) => u.transactionId.equals(transactionId))).get();
    return rows.length;
  }

  /// 用户手动改回本金额（RFC-007）：同事务按新 A 重算派生值、状态与审计。
  /// AI 不可调用此入口（AI 工具白名单排除 repayable 金额）。
  Future<void> updateAmount(int transactionId, int newAmountCents) async {
    Money.cents(newAmountCents);
    final now = clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    await db.transaction(() async {
      final item = await getItem(transactionId);
      if (item == null) throw StateError('回本项不存在');
      final txn = await (db.select(db.transactions)..where((t) => t.id.equals(transactionId))).getSingleOrNull();
      if (txn == null) throw StateError('关联支出不存在');
      final before = jsonEncode({'amount_cents': txn.amountCents, 'status': item.status});
      await (db.update(db.transactions)..where((t) => t.id.equals(transactionId))).write(
        TransactionsCompanion(amountCents: Value(newAmountCents), updatedAt: Value(nowMs)),
      );
      // 重算状态（cancelled 不自动改）
      if (item.status != 'cancelled') {
        final k = repaymentCompletedUnits(
          mode: item.amortizeMode,
          expectedUses: item.expectedUses,
          expectedMonths: item.expectedMonths,
          startDate: item.startDate,
          usedCount: await usedCount(transactionId),
          now: now,
        );
        final done = k >= (item.amortizeMode == 'by_uses' ? (item.expectedUses ?? 1) : (item.expectedMonths ?? 1));
        final newStatus = done ? 'done' : 'active';
        if (newStatus != item.status) {
          await (db.update(db.repayableItems)..where((r) => r.transactionId.equals(transactionId)))
              .write(RepayableItemsCompanion(status: Value(newStatus)));
        }
      }
      await db.into(db.aiAuditLogs).insert(AiAuditLogsCompanion.insert(
            actor: 'user',
            action: 'update',
            entityType: 'transaction',
            entityId: transactionId,
            beforeJson: Value(before),
            afterJson: Value(jsonEncode({'amount_cents': newAmountCents})),
            createdAt: nowMs,
          ));
    });
  }

  /// 取消回本：status=cancelled，进度冻结、日志保留。
  Future<void> cancel(int transactionId) async {
    await (db.update(db.repayableItems)..where((r) => r.transactionId.equals(transactionId)))
        .write(const RepayableItemsCompanion(status: Value('cancelled')));
  }

  Future<RepayableView?> getView(int transactionId) async {
    final rows = await db.customSelect(
      '''
      SELECT r.transaction_id, r.amortize_mode, r.expected_uses, r.expected_months,
             r.start_date, r.status, t.amount_cents, t.local_date, t.note,
             (SELECT COUNT(*) FROM usage_logs u WHERE u.transaction_id = r.transaction_id) AS used_count
      FROM repayable_items r
      JOIN transactions t ON t.id = r.transaction_id
      WHERE r.transaction_id = ? AND t.deleted_at IS NULL
      ''',
      variables: [Variable<int>(transactionId)],
      readsFrom: {db.repayableItems, db.transactions, db.usageLogs},
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return RepayableView(
      transactionId: r.read<int>('transaction_id'),
      mode: r.read<String>('amortize_mode'),
      expectedUses: r.readNullable<int>('expected_uses'),
      expectedMonths: r.readNullable<int>('expected_months'),
      startDate: r.read<String>('start_date'),
      status: r.read<String>('status'),
      amountCents: r.read<int>('amount_cents'),
      localDate: r.read<String>('local_date'),
      note: r.readNullable<String>('note'),
      usedCount: r.read<int>('used_count'),
    );
  }

  Future<List<UsageLog>> usageLogs(int transactionId) async {
    final q = db.select(db.usageLogs)
      ..where((u) => u.transactionId.equals(transactionId))
      ..orderBy([(u) => OrderingTerm.desc(u.usedAt)]);
    return q.get();
  }
}
