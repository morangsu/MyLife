import 'package:flutter/foundation.dart';

import '../domain/catch_up_service.dart';
import 'notification_service.dart';

/// 提醒协调器：启动/周期任务执行 catchUp，并重排未来精确通知。
class ReminderCoordinator {
  final CatchUpService catchUp;
  final LocalNotificationService notifications;

  ReminderCoordinator({required this.catchUp, required this.notifications});

  Future<List<ReminderEvent>> runCatchUp({bool show = true}) async {
    final events = await catchUp.catchUp();
    if (show) {
      await notifications.init();
      for (final e in events) {
        await notifications.show(e);
      }
    }
    await scheduleUpcoming();
    return events;
  }

  Future<void> scheduleUpcoming() async {
    final planned = await catchUp.upcoming();
    await notifications.init();
    for (final p in planned) {
      await notifications.schedule(p.event, p.at);
    }
  }

  /// 回到前台时幂等确认 WorkManager 周期任务仍然存在（update 保留既有计时）。
  Future<void> ensureBackgroundRegistered() async {
    if (kIsWeb) return;
    try {
      await notifications.registerPeriodicCatchUp();
    } catch (_) {}
  }

  /// App 启动调用（失败不阻断首屏）。
  Future<void> bootstrapOnStart() async {
    if (kIsWeb) return;
    try {
      await notifications.registerPeriodicCatchUp();
      await runCatchUp();
    } catch (_) {}
  }
}
