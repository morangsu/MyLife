import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../../../core/clock/clock.dart';
import '../../../core/tags/tag_service.dart';
import '../../ledger/data/ledger_repository.dart';
import '../../settings/data/db_encryption_service.dart';
import '../../sync/data/background_sync.dart';
import '../domain/catch_up_service.dart';

const String reminderChannelId = 'mylife_reminders';
const String periodicCatchUpTask = 'mylife.periodic.catchup';
const String periodicSyncTask = 'mylife.periodic.sync';

/// WorkManager 后台回调入口（独立 isolate）：打开数据库 → catchUp → 展示提醒。
@pragma('vm:entry-point')
void reminderBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final db = await openAppDatabase();
    try {
      final clock = const SystemClock();
      if (task == periodicSyncTask) {
        try {
          await runBackgroundCloudSync(db, clock);
          return true;
        } catch (e) {
          debugPrint('periodic cloud sync failed: $e');
          return false;
        }
      }
      final catchUp = CatchUpService(
        db: db,
        clock: clock,
        ledger: LedgerRepository(db, clock, TagService(db)),
      );
      final events = await catchUp.catchUp();
      final notifier = LocalNotificationService();
      await notifier.init();
      for (final e in events) {
        await notifier.show(e);
      }
    } catch (e) {
      debugPrint('periodic catchUp failed: $e');
    } finally {
      await db.close();
    }
    return true;
  });
}

/// 本地通知封装：flutter_local_notifications（精确通知）+ workmanager（非精确周期任务）。
class LocalNotificationService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  bool get isReady => _ready;

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {}
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  NotificationDetails get _details => const NotificationDetails(
        android: AndroidNotificationDetails(
          reminderChannelId,
          '到期提醒',
          channelDescription: '待办、信用卡账单、订阅、预算提醒',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );

  Future<bool> notificationsEnabled() async {
    await init();
    if (!_ready) return false;
    try {
      final enabled = await _android?.areNotificationsEnabled();
      return enabled ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationsPermission() async {
    await init();
    try {
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> canScheduleExact() async {
    await init();
    try {
      return await _android?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestExactAlarmPermission() async {
    await init();
    try {
      return await _android?.requestExactAlarmsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> show(ReminderEvent e) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.show(
        id: e.notificationId,
        title: e.title,
        body: e.body,
        notificationDetails: _details,
        payload: e.type,
      );
    } catch (_) {}
  }

  Future<void> schedule(ReminderEvent e, DateTime at) async {
    await init();
    if (!_ready) return;
    if (!at.isAfter(DateTime.now())) return;
    try {
      final exact = await canScheduleExact();
      await _plugin.zonedSchedule(
        id: e.notificationId,
        title: e.title,
        body: e.body,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: _details,
        androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: e.type,
      );
    } catch (_) {}
  }

  Future<void> cancel(int id) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  /// 注册 WorkManager 周期任务（最小 15 分钟）；仅 Android。
  Future<void> registerPeriodicCatchUp() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Workmanager().initialize(reminderBackgroundDispatcher);
      await Workmanager().registerPeriodicTask(
        periodicCatchUpTask,
        'mylifePeriodicCatchUp',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.notRequired),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
      await Workmanager().registerPeriodicTask(
        periodicSyncTask,
        'mylifePeriodicCloudSync',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } catch (_) {}
  }
}
