import 'package:drift/drift.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/money/money.dart';
import '../../ledger/data/ledger_repository.dart';
part 'catch_up_service_reminders.dart';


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
  Future<List<PlannedReminder>> upcoming() => CatchUpServiceReminders(this).upcomingImpl();

  Future<void> _backfillBills(DateTime now) => CatchUpServiceReminders(this).backfillBillsImpl(now);
  Future<void> _markOverdue(String today, int nowMs) => CatchUpServiceReminders(this).markOverdueImpl(today, nowMs);
  Future<void> _collectTodos(int nowMs, String today, List<ReminderEvent> events) => CatchUpServiceReminders(this).collectTodosImpl(nowMs, today, events);
  Future<void> _collectSubscriptions(int nowMs, List<ReminderEvent> events) => CatchUpServiceReminders(this).collectSubscriptionsImpl(nowMs, events);
  Future<void> _collectBills(String today, int nowMs, List<ReminderEvent> events) => CatchUpServiceReminders(this).collectBillsImpl(today, nowMs, events);
  Future<void> _collectBudgets(DateTime now, List<ReminderEvent> events) => CatchUpServiceReminders(this).collectBudgetsImpl(now, events);
}
