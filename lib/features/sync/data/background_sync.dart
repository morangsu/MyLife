import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../../../core/database/database.dart';
import '../../../core/app_diagnostics.dart';
import '../../ai_assist/data/ai_config_store.dart';
import '../../settings/data/backup_service.dart';
import '../../settings/data/cloud_sync_service.dart';
import '../domain/sync_models.dart';
import 'auto_sync_coordinator.dart';

/// 后台周期同步诊断摘要（只含时间与错误文本，不存密钥/令牌）。
class BackgroundSyncSummary {
  final int? lastAttemptAt;
  final int? lastSuccessAt;
  final String? lastError;
  const BackgroundSyncSummary({this.lastAttemptAt, this.lastSuccessAt, this.lastError});
  bool get isEmpty => lastAttemptAt == null && lastSuccessAt == null && (lastError == null || lastError!.isEmpty);
}

/// 后台周期同步的状态落盘：主 isolate 云同步页可读取，独立后台 isolate 可写入。
class BackgroundSyncDiagnostics {
  static const String attemptKey = 'sync.bg_last_attempt_at';
  static const String successKey = 'sync.bg_last_success_at';
  static const String errorKey = 'sync.bg_last_error';

  final AppSettingsService _settings;
  final Clock _clock;
  BackgroundSyncDiagnostics(AppDatabase db, this._clock) : _settings = AppSettingsService(db, _clock);

  Future<BackgroundSyncSummary> load() async {
    try {
      final a = await _settings.getInt(attemptKey);
      final s = await _settings.getInt(successKey);
      final e = await _settings.get(errorKey);
      return BackgroundSyncSummary(lastAttemptAt: a, lastSuccessAt: s, lastError: (e == null || e.isEmpty) ? null : e);
    } catch (_) {
      return const BackgroundSyncSummary();
    }
  }

  Future<void> recordAttempt() async {
    try {
      await _settings.set(attemptKey, '${_clock.now().millisecondsSinceEpoch}');
    } catch (_) {}
  }

  Future<void> recordSuccess() async {
    final now = '${_clock.now().millisecondsSinceEpoch}';
    try {
      await _settings.set(attemptKey, now);
      await _settings.set(successKey, now);
      await _settings.delete(errorKey);
      AppDiagnostics.instance.add('sync', 'background sync succeeded');
    } catch (_) {}
  }

  Future<void> recordFailure(Object error) async {
    final now = '${_clock.now().millisecondsSinceEpoch}';
    final msg = const LineSplitter().convert(error.toString()).join(' ').replaceAll(RegExp(' +'), ' ').trim();
    final short = msg.length > 240 ? '${msg.substring(0, 240)}…' : msg;
    try {
      await _settings.set(attemptKey, now);
      await _settings.set(errorKey, short.isEmpty ? '未知错误' : short);
      AppDiagnostics.instance.add('sync', 'background sync failed', level: 'error', error: short);
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      await _settings.delete(attemptKey);
      await _settings.delete(successKey);
      await _settings.delete(errorKey);
    } catch (_) {}
  }
}

/// 后台周期同步入口（WorkManager 独立 isolate 调用；也可注入内存存储/MockClient 测试）。
/// 仅在「自动同步开关开启 + 云同步配置开启」时执行增量+媒体同步；否则返回 null。
Future<SyncReport?> runBackgroundCloudSync(
  AppDatabase db,
  Clock clock, {
  KeyValueStore? keyValueStore,
  http.Client Function()? clientFactory,
}) async {
  final appSettings = AppSettingsService(db, clock);
  if (!await appSettings.getBool(AutoSyncCoordinator.autoEnabledKey, defaultValue: true)) return null;
  final kv = keyValueStore ?? SecureKeyValueStore();
  final store = CloudSyncStore(kv);
  final cfg = await store.loadConfig();
  if (!cfg.enabled) return null;
  final diagnostics = BackgroundSyncDiagnostics(db, clock);
  await diagnostics.recordAttempt();
  final svc = CloudSyncService(store: store, backup: BackupService(db, clock), clientFactory: clientFactory);
  try {
    final report = await svc.syncIncremental();
    await diagnostics.recordSuccess();
    return report;
  } catch (e) {
    await diagnostics.recordFailure(e);
    rethrow;
  }
}
