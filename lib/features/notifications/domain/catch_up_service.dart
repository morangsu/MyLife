import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../ledger/data/ledger_repository.dart';

/// 提醒事件（用于本地通知 / 补算）。type: todo | bill | subscription | budget。
class ReminderEvent {
  final String type;
  final int entityId;
  final int notificationId;
  final String title;
  final String body;
  final DateTime at;

  const ReminderEvent({
    required this.type,
    required this.entityId,
    required this.notificationId,
    required this.title,
    required this.body,
    required this.at,
  });
}

class PlannedReminder {
  final ReminderEvent event;
  final DateTime at;
  const PlannedReminder(this.event, this.at);
}

/// 启动补算 / 周期任务共用的提醒 domain 逻辑（RFC-004 / RFC-028）：
/// 1) 账单按账期补建占位账单（金额 NULL，不覆盖手改）
/// 2) 逾期检查（due_date < 今天 → overdue）
/// 3) 待办到期补提醒（todos.reminded 去抖）
/// 4) 订阅续费提醒（subscriptions.remind_sent_at 去抖，不自动记账）
/// 5) 信用卡到期提醒（credit_card_bills.remind_sent_at 去抖）
/// 6) 预算去抖提醒（budget_alerts.near/over_notified，RFC-017）
class CatchUpService {
  final AppDatabase db;
  final Clock clock;
  final LedgerRepository ledger;

  CatchUpService({required this.db, required this.clock, required this.ledger});

  /// 触发所有到期提醒并写去抖标记；返回本次新触发的事件。
  /// 全部在同一事务内完成，并发安全检查由单写者串行化保证。
  Future<List<ReminderEvent>> catchUp() async {
    final events = <ReminderEvent>[];
    final now = clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    final today = localDate(now);
    await db.transaction(() async {
      await _backfillBills(now);
      await _markOverdue(today, nowMs);
      await _collectTodos(nowMs, today, events);
      await _collectSubscriptions(nowMs, events);
      await _collectBills(today, nowMs, events);
      await _collectBudgets(now, events);
    });
    return events;
  }

  /// 未来将到来的提醒（用于 exact 调度）。不含已触发 / 已去抖的条目。
  Future<List<PlannedReminder>> upcoming() async {
    final out = <PlannedReminder>[];
    final now = clock.now();
    final nowMs = now.millisecondsSinceEpoch;
    final today = localDate(now);

    // 待办
    final todos = await (db.select(db.todos)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.done.equals(false) &
              t.reminded.isNull() &
              t.dueAt.isNotNull() &
              t.dueAt.isBiggerThanValue(nowMs)))
        .get();
    for (final t in todos) {
      final at = DateTime.fromMillisecondsSinceEpoch(t.dueAt!);
      out.add(PlannedReminder(
        ReminderEvent(
          type: 'todo',
          entityId: t.id,
          notificationId: 100000 + t.id,
          title: '待办到期',
          body: t.title,
          at: at,
        ),
        at,
      ));
    }

    // 信用卡账单
    final bills = await (db.select(db.creditCardBills)
          ..where((b) =>
              b.deletedAt.isNull() &
              b.remindSentAt.isNull() &
              b.status.isIn(['pending', 'partial'])))
        .get();
    for (final bill in bills) {
      final card = await (db.select(db.creditCards)..where((c) => c.id.equals(bill.cardId))).getSingleOrNull();
      if (card == null || card.deletedAt != null || card.status != 'active' || !card.remindEnabled) continue;
      final due = parseLocalDate(bill.dueDate);
      final at = DateTime(due.year, due.month, due.day - card.remindDays, 9);
      if (localDate(at).compareTo(today) < 0) continue;
      if (!at.isAfter(now)) continue;
      out.add(PlannedReminder(
        ReminderEvent(
          type: 'bill',
          entityId: bill.id,
          notificationId: 200000 + bill.id,
          title: '信用卡账单提醒',
          body: _billBody(card, bill),
          at: at,
        ),
        at,
      ));
    }

    // 订阅：按用户配置的提前天数（默认 3 天）在当天 9:00 提醒
    final lead = await _subscriptionLeadDays();
    final subs = await (db.select(db.subscriptions)
          ..where((s) =>
              s.status.equals('active') &
              s.remindSentAt.isNull() &
              s.nextBillingAt.isNotNull() &
              s.nextBillingAt.isBiggerThanValue(nowMs)))
        .get();
    for (final sub in subs) {
      final txn = await (db.select(db.transactions)..where((t) => t.id.equals(sub.transactionId))).getSingleOrNull();
      if (txn == null || txn.deletedAt != null) continue;
      final due = DateTime.fromMillisecondsSinceEpoch(sub.nextBillingAt!);
      final at = DateTime(due.year, due.month, due.day - lead, 9);
      if (localDate(at).compareTo(today) < 0) continue;
      if (!at.isAfter(now)) continue;
      out.add(PlannedReminder(
        ReminderEvent(
          type: 'subscription',
          entityId: sub.transactionId,
          notificationId: 300000 + sub.transactionId,
          title: '订阅续费提醒',
          body: '${txn.note ?? '订阅'}将于 ${localDate(due)} 续费（${Money.cents(txn.amountCents).format(symbol: true)}），请确认（不会自动记账）',
          at: at,
        ),
        at,
      ));
    }
    return out;
  }

  Future<void> _backfillBills(DateTime now) async {
    final cards = await (db.select(db.creditCards)
          ..where((c) => c.deletedAt.isNull() & c.status.equals('active')))
        .get();
    final currentMonth = monthKey(now);
    final curParts = currentMonth.split('-');
    final curY = int.parse(curParts[0]);
    final curM = int.parse(curParts[1]);
    for (final card in cards) {
      final bills = await (db.select(db.creditCardBills)
            ..where((b) => b.cardId.equals(card.id) & b.deletedAt.isNull()))
          .get();
      String? last;
      for (final b in bills) {
        if (last == null || b.statementMonth.compareTo(last) > 0) last = b.statementMonth;
      }
      int y;
      int m;
      if (last != null) {
        final p = last.split('-');
        y = int.parse(p[0]);
        m = int.parse(p[1]) + 1;
        if (m > 12) {
          m = 1;
          y++;
        }
      } else {
        final created = DateTime.fromMillisecondsSinceEpoch(card.createdAt);
        y = created.year;
        m = created.month;
      }
      // 已超过当前月：不补建
      while (y < curY || (y == curY && m <= curM)) {
        final month = '$y-${m.toString().padLeft(2, '0')}';
        if (!bills.any((b) => b.statementMonth == month)) {
          final due = MonthDay.date(y, m, card.dueDay);
          final nowMs = clock.now().millisecondsSinceEpoch;
          await db.into(db.creditCardBills).insert(CreditCardBillsCompanion.insert(
                cardId: card.id,
                statementMonth: month,
                dueDate: localDate(due),
                createdAt: nowMs,
                updatedAt: nowMs,
              ));
        }
        m++;
        if (m > 12) {
          m = 1;
          y++;
        }
      }
    }
  }

  Future<void> _markOverdue(String today, int nowMs) async {
    await (db.update(db.creditCardBills)
          ..where((b) =>
              b.deletedAt.isNull() &
              b.dueDate.isSmallerThanValue(today) &
              b.status.isIn(['pending', 'partial'])))
        .write(CreditCardBillsCompanion(
      status: const Value('overdue'),
      updatedAt: Value(nowMs),
    ));
  }

  Future<void> _collectTodos(int nowMs, String today, List<ReminderEvent> events) async {
    final todos = await (db.select(db.todos)
          ..where((t) =>
              t.deletedAt.isNull() &
              t.done.equals(false) &
              t.reminded.isNull() &
              t.dueAt.isNotNull() &
              t.dueAt.isSmallerThanValue(nowMs + 1)))
        .get();
    for (final t in todos) {
      await (db.update(db.todos)..where((x) => x.id.equals(t.id)))
          .write(TodosCompanion(reminded: Value(nowMs), updatedAt: Value(nowMs)));
      final due = DateTime.fromMillisecondsSinceEpoch(t.dueAt!);
      final hh = due.hour.toString().padLeft(2, '0');
      final mm = due.minute.toString().padLeft(2, '0');
      events.add(ReminderEvent(
        type: 'todo',
        entityId: t.id,
        notificationId: 100000 + t.id,
        title: '待办到期',
        body: '${t.title} · ${localDate(due)} $hh:$mm',
        at: DateTime.fromMillisecondsSinceEpoch(nowMs),
      ));
    }
  }

  Future<int> _subscriptionLeadDays() => AppSettingsService(db, clock).subscriptionRemindDays();

  Future<void> _collectSubscriptions(int nowMs, List<ReminderEvent> events) async {
    final today = localDate(DateTime.fromMillisecondsSinceEpoch(nowMs));
    final lead = await _subscriptionLeadDays();
    final subs = await (db.select(db.subscriptions)
          ..where((s) =>
              s.status.equals('active') &
              s.remindSentAt.isNull() &
              s.nextBillingAt.isNotNull()))
        .get();
    for (final sub in subs) {
      final txn = await (db.select(db.transactions)..where((t) => t.id.equals(sub.transactionId))).getSingleOrNull();
      if (txn == null || txn.deletedAt != null) continue;
      final due = DateTime.fromMillisecondsSinceEpoch(sub.nextBillingAt!);
      final remindDate = localDate(due.subtract(Duration(days: lead)));
      if (today.compareTo(remindDate) < 0) continue;
      await (db.update(db.subscriptions)..where((x) => x.transactionId.equals(sub.transactionId)))
          .write(SubscriptionsCompanion(remindSentAt: Value(nowMs)));
      events.add(ReminderEvent(
        type: 'subscription',
        entityId: sub.transactionId,
        notificationId: 300000 + sub.transactionId,
        title: '订阅续费提醒',
        body: '${txn.note ?? '订阅'}将于 ${localDate(due)} 续费（${Money.cents(txn.amountCents).format(symbol: true)}），请确认（不会自动记账）',
        at: DateTime.fromMillisecondsSinceEpoch(nowMs),
      ));
    }
  }

  Future<void> _collectBills(String today, int nowMs, List<ReminderEvent> events) async {
    final bills = await (db.select(db.creditCardBills)
          ..where((b) =>
              b.deletedAt.isNull() &
              b.remindSentAt.isNull() &
              b.status.isIn(['pending', 'partial', 'overdue'])))
        .get();
    for (final bill in bills) {
      final card = await (db.select(db.creditCards)..where((c) => c.id.equals(bill.cardId))).getSingleOrNull();
      if (card == null || card.deletedAt != null || card.status != 'active' || !card.remindEnabled) continue;
      final due = parseLocalDate(bill.dueDate);
      final remindDate = localDate(due.subtract(Duration(days: card.remindDays)));
      if (remindDate.compareTo(today) > 0) continue;
      await (db.update(db.creditCardBills)..where((b) => b.id.equals(bill.id)))
          .write(CreditCardBillsCompanion(remindSentAt: Value(nowMs)));
      events.add(ReminderEvent(
        type: 'bill',
        entityId: bill.id,
        notificationId: 200000 + bill.id,
        title: '信用卡账单提醒',
        body: _billBody(card, bill),
        at: DateTime.fromMillisecondsSinceEpoch(nowMs),
      ));
    }
  }

  String _billBody(CreditCard card, CreditCardBill bill) {
    final name = card.cardNickname?.isNotEmpty == true ? card.cardNickname! : card.bankName;
    final amount = bill.statementAmountCents != null
        ? '应还 ${Money.cents(bill.statementAmountCents!).format(symbol: true)}'
        : '应还额待填写';
    final state = bill.status == 'overdue' ? '已逾期' : '即将到期';
    return '$name ${bill.statementMonth} 账期 $state · 到期日 ${bill.dueDate} · $amount';
  }

  Future<void> _collectBudgets(DateTime now, List<ReminderEvent> events) async {
    final month = monthKey(now);
    final alerts = await ledger.checkBudgetAlerts(month);
    if (alerts.isEmpty) return;
    final cats = await db.select(db.categories).get();
    final catName = {for (final c in cats) c.id: c.name};
    for (final a in alerts) {
      final name = a.categoryId == 0 ? '总预算' : (catName[a.categoryId] ?? '分类 ${a.categoryId}');
      final key = (int.parse(month.replaceAll('-', '')) % 1000) * 1000 + a.categoryId;
      events.add(ReminderEvent(
        type: 'budget',
        entityId: a.categoryId,
        notificationId: 400000 + key,
        title: a.kind == 'over' ? '预算超支' : '预算接近上限',
        body: '$name：已用 ${Money.cents(a.spentCents).format(symbol: true)} / ${Money.cents(a.limitCents).format(symbol: true)}',
        at: now,
      ));
    }
  }
}
