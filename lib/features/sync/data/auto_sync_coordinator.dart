import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/app_settings_service.dart';
import '../domain/sync_models.dart';

enum AutoSyncState { idle, syncing, success, error }

class AutoSyncStatus {
  final AutoSyncState state;
  final int? lastSyncAt;
  final String? error;
  final bool dirty;
  final bool autoEnabled;
  final int uploadedOps;
  final int appliedOps;
  final int conflicts;
  const AutoSyncStatus({this.state = AutoSyncState.idle, this.lastSyncAt, this.error, this.dirty = false, this.autoEnabled = true, this.uploadedOps = 0, this.appliedOps = 0, this.conflicts = 0});
  AutoSyncStatus copyWith({AutoSyncState? state, int? lastSyncAt, String? error, bool? dirty, bool? autoEnabled, int? uploadedOps, int? appliedOps, int? conflicts, bool clearError = false}) => AutoSyncStatus(
        state: state ?? this.state,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        error: clearError ? null : (error ?? this.error),
        dirty: dirty ?? this.dirty,
        autoEnabled: autoEnabled ?? this.autoEnabled,
        uploadedOps: uploadedOps ?? this.uploadedOps,
        appliedOps: appliedOps ?? this.appliedOps,
        conflicts: conflicts ?? this.conflicts,
      );
}

typedef AutoSyncRunner = Future<SyncReport> Function();

/// 自动增量同步协调器：
/// - 启动（首帧后）自动同步一次；
/// - 数据变化（revision 变更）只打脏标记，按 `debounce`（默认 10s）合并窗口，
///   持续修改最长 `maxDelay`（默认 60s）强制同步一次；
/// - 失败按 retryDelays 退避；单飞锁；远端合入后通知界面刷新且不反向触发自身；
/// - 手动上传/恢复不经过此协调器（由 CloudSyncService 自身锁互斥）。
class AutoSyncCoordinator {
  final AppSettingsService settings;
  final Clock clock;
  final ValueNotifier<int> revision;
  final AutoSyncRunner runner;
  final Future<bool> Function()? cloudEnabled;
  final Duration debounce;
  final Duration maxDelay;
  final List<Duration> retryDelays;

  static const String autoEnabledKey = 'sync.auto_enabled';
  static const String lastSyncAtKey = 'sync.last_sync_at';

  final ValueNotifier<AutoSyncStatus> status = ValueNotifier(const AutoSyncStatus());

  Timer? _timer;
  Timer? _retryTimer;
  bool _dirty = false;
  bool _running = false;
  bool _started = false;
  bool _disposed = false;
  bool _foreground = true;
  bool _retryPending = false;
  int? _firstDirtyAt;
  int _retryIndex = 0;
  int _suppress = 0;

  AutoSyncCoordinator({
    required this.settings,
    required this.clock,
    required this.revision,
    required this.runner,
    this.cloudEnabled,
    this.debounce = const Duration(seconds: 10),
    this.maxDelay = const Duration(seconds: 60),
    this.retryDelays = const [Duration(seconds: 30), Duration(minutes: 2), Duration(minutes: 5), Duration(minutes: 15)],
  });

  void start() {
    if (_started || _disposed) return;
    _started = true;
    revision.addListener(_onRevision);
    unawaited(_loadStatus());
  }

  Future<void> _loadStatus() async {
    try {
      final auto = await settings.getBool(autoEnabledKey, defaultValue: true);
      final last = await settings.getInt(lastSyncAtKey);
      if (_disposed) return;
      status.value = status.value.copyWith(autoEnabled: auto, lastSyncAt: last);
    } catch (_) {}
  }

  void _onRevision() {
    if (_suppress > 0) return;
    markDirty();
  }

  Future<bool> _isEnabled() async {
    try {
      final auto = await settings.getBool(autoEnabledKey, defaultValue: true);
      if (!auto) return false;
      if (cloudEnabled != null) return await cloudEnabled!();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 应用生命周期：仅在前台（resumed）自动同步；后台暂停计时器并保留脏标/待重试。
  void setForeground(bool value) {
    if (_disposed || _foreground == value) return;
    _foreground = value;
    if (!value) {
      _timer?.cancel();
      _timer = null;
      if (_retryTimer != null) {
        _retryTimer!.cancel();
        _retryTimer = null;
        _retryPending = true;
      }
      return;
    }
    if (_retryPending) {
      _retryPending = false;
      _dirty = true;
      unawaited(_run());
    } else if (_dirty) {
      _scheduleRun(immediate: true);
    }
  }

  /// 标记有本地变化；合并邻近多次修改，不立即联网。
  void markDirty({bool immediate = false}) {
    if (_disposed || !_started) return;
    _dirty = true;
    status.value = status.value.copyWith(dirty: true);
    if (_retryTimer != null) {
      _retryTimer!.cancel();
      _retryTimer = null;
    }
    _retryPending = false;
    _scheduleRun(immediate: immediate);
  }

  void _scheduleRun({required bool immediate}) {
    if (_disposed || _running || !_foreground) return;
    _timer?.cancel();
    _timer = null;
    if (immediate) {
      unawaited(_run());
      return;
    }
    final now = clock.now().millisecondsSinceEpoch;
    _firstDirtyAt ??= now;
    var delay = debounce;
    final remain = maxDelay - Duration(milliseconds: now - _firstDirtyAt!);
    if (remain <= Duration.zero) {
      _firstDirtyAt = null;
      unawaited(_run());
      return;
    }
    if (delay > remain) delay = remain;
    _timer = Timer(delay, () {
      _timer = null;
      _firstDirtyAt = null;
      unawaited(_run());
    });
  }

  /// 启动（应用首帧后）调用：无论是否有本地变更先同步一次。
  Future<void> onAppStart() async {
    if (_disposed) return;
    start();
    if (!await _isEnabled()) {
      status.value = status.value.copyWith(autoEnabled: await settings.getBool(autoEnabledKey, defaultValue: true), dirty: false);
      return;
    }
    _dirty = true;
    if (!_foreground) return;
    await _run();
  }

  /// 手动“立即同步”（云同步页重试/同步按钮）。
  Future<void> syncNow() async {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _firstDirtyAt = null;
    _dirty = true;
    await _run();
  }

  Future<void> setAutoEnabled(bool value) async {
    await settings.setBool(autoEnabledKey, value);
    if (!value) {
      _timer?.cancel();
      _timer = null;
      _retryTimer?.cancel();
      _retryTimer = null;
      _dirty = false;
      _retryPending = false;
      _firstDirtyAt = null;
    }
    if (_disposed) return;
    status.value = status.value.copyWith(autoEnabled: value, dirty: value ? _dirty : false, clearError: !value);
    if (value) {
      _dirty = true;
      _scheduleRun(immediate: true);
    }
  }

  Future<void> _run() async {
    if (_disposed || _running || !_dirty || !_foreground) return;
    if (!await _isEnabled()) {
      _dirty = false;
      _firstDirtyAt = null;
      status.value = status.value.copyWith(dirty: false, autoEnabled: await settings.getBool(autoEnabledKey, defaultValue: true));
      return;
    }
    if (_disposed || _running || !_dirty || !_foreground) return;
    _running = true;
    _dirty = false;
    _firstDirtyAt = null;
    _timer?.cancel();
    _timer = null;
    status.value = status.value.copyWith(state: AutoSyncState.syncing, clearError: true, dirty: false, autoEnabled: true);
    try {
      final report = await runner();
      _retryIndex = 0;
      _retryPending = false;
      _retryTimer?.cancel();
      _retryTimer = null;
      if (report.appliedOps > 0) _notifyRemoteApplied();
      if (_disposed) return;
      status.value = status.value.copyWith(
        state: AutoSyncState.success,
        lastSyncAt: clock.now().millisecondsSinceEpoch,
        clearError: true,
        dirty: _dirty,
        uploadedOps: report.uploadedOps,
        appliedOps: report.appliedOps,
        conflicts: report.conflicts,
      );
    } catch (e) {
      if (_disposed) return;
      final delayIndex = math.min(_retryIndex, math.max(0, retryDelays.length - 1));
      _retryIndex = math.min(_retryIndex + 1, math.max(0, retryDelays.length - 1));
      status.value = status.value.copyWith(state: AutoSyncState.error, error: '$e', dirty: _dirty);
      _retryPending = retryDelays.isNotEmpty;
      _scheduleRetry(delayIndex);
    } finally {
      _running = false;
      if (_dirty && !_disposed) markDirty();
    }
  }

  void _scheduleRetry(int delayedIndex) {
    if (_disposed || retryDelays.isEmpty) return;
    _retryTimer?.cancel();
    if (!_foreground) {
      _retryPending = true;
      return;
    }
    final delay = retryDelays[delayedIndex];
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _retryPending = false;
      _dirty = true;
      unawaited(_run());
    });
  }

  void _notifyRemoteApplied() {
    _suppress++;
    revision.value++;
    _suppress--;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _retryTimer?.cancel();
    if (_started) revision.removeListener(_onRevision);
    status.dispose();
  }
}