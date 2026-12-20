import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/features/sync/data/auto_sync_coordinator.dart';
import 'package:my_life/features/sync/domain/sync_models.dart';

void main() {
  late AppDatabase db;
  late AppSettingsService settings;
  late ValueNotifier<int> revision;
  late AutoSyncCoordinator coordinator;
  late int calls;
  late bool cloudOn;
  late Future<SyncReport> Function(int call) fn;

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  setUp(() async {
    db = AppDatabase.memory();
    settings = AppSettingsService(db, const SystemClock());
    revision = ValueNotifier(0);
    calls = 0;
    cloudOn = true;
    fn = (i) async => const SyncReport();
    coordinator = AutoSyncCoordinator(
      settings: settings,
      clock: const SystemClock(),
      revision: revision,
      runner: () { calls++; return fn(calls); },
      cloudEnabled: () async => cloudOn,
      debounce: const Duration(milliseconds: 25),
      maxDelay: const Duration(milliseconds: 80),
      retryDelays: const [Duration(milliseconds: 30), Duration(milliseconds: 60)],
    );
  });

  tearDown(() async {
    coordinator.dispose();
    revision.dispose();
    await db.close();
  });

  test('启动自动同步一次；邻近多次更改合并为一次同步', () async {
    coordinator.start();
    await coordinator.onAppStart();
    expect(calls, 1);
    expect(coordinator.status.value.state, AutoSyncState.success);
    expect(coordinator.status.value.lastSyncAt, isNotNull);

    revision.value++;
    await wait(8);
    revision.value++;
    await wait(8);
    revision.value++;
    expect(calls, 1, reason: '消抖窗口内不应上传');
    await wait(90);
    expect(calls, 2, reason: '三次更改合并为一次同步');
  });

  test('持续更改到达最长等待时间也会触发一次同步', () async {
    coordinator.start();
    await coordinator.onAppStart();
    final base = calls;
    for (var i = 0; i < 12; i++) {
      revision.value++;
      await wait(10);
    }
    await wait(80);
    expect(calls, greaterThanOrEqualTo(base + 2), reason: '最长窗口强制同步 + 最后一次消抖同步');
  });

  test('云同步未开启时不发起自动同步', () async {
    cloudOn = false;
    coordinator.start();
    await coordinator.onAppStart();
    revision.value++;
    await wait(80);
    expect(calls, 0);
    expect(coordinator.status.value.dirty, isFalse);
  });

  test('失败后按退避重试并恢复成功状态', () async {
    fn = (i) async {
      if (i == 1) throw const SyncException('网络不可用');
      return const SyncReport(appliedOps: 2);
    };
    coordinator.start();
    await coordinator.onAppStart();
    expect(calls, 1);
    expect(coordinator.status.value.state, AutoSyncState.error);
    expect(coordinator.status.value.error, contains('网络不可用'));
    await wait(110);
    expect(calls, greaterThanOrEqualTo(2));
    expect(coordinator.status.value.state, AutoSyncState.success);
  });

  test('远端合入后通知界面刷新，但不反向触发再次同步', () async {
    fn = (i) async => const SyncReport(appliedOps: 3);
    coordinator.start();
    await coordinator.onAppStart();
    expect(calls, 1);
    expect(revision.value, 1);
    await wait(80);
    expect(calls, 1);
  });

  test('开关：关闭后不再自动同步，开启立即触发；syncNow 可手动触发', () async {
    coordinator.start();
    await coordinator.setAutoEnabled(false);
    revision.value++;
    await wait(60);
    expect(calls, 0);
    expect(coordinator.status.value.autoEnabled, isFalse);
    await coordinator.setAutoEnabled(true);
    await wait(40);
    expect(calls, 1);
    await coordinator.syncNow();
    expect(calls, 2);
  });

  test('后台暂停自动同步与计时器，回到前台补同步', () async {
    coordinator.start();
    await coordinator.onAppStart();
    expect(calls, 1);
    coordinator.setForeground(false);
    revision.value++;
    await wait(70);
    expect(calls, 1, reason: '后台不触发消抖同步');
    expect(coordinator.status.value.dirty, isTrue);
    coordinator.setForeground(true);
    await wait(45);
    expect(calls, 2, reason: '回前台立即补同步');
    expect(coordinator.status.value.dirty, isFalse);
  });

  test('失败退避遇后台暂停，回前台立即重试', () async {
    fn = (i) async {
      if (i == 1) throw const SyncException('离线');
      return const SyncReport();
    };
    coordinator.start();
    await coordinator.onAppStart();
    expect(calls, 1);
    expect(coordinator.status.value.state, AutoSyncState.error);
    coordinator.setForeground(false);
    await wait(120);
    expect(calls, 1, reason: '后台不执行退避重试');
    coordinator.setForeground(true);
    await wait(45);
    expect(calls, 2);
    expect(coordinator.status.value.state, AutoSyncState.success);
  });
}