import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/settings/data/cloud_sync_service.dart';
import 'package:my_life/features/settings/data/sync_key_codec.dart';
import 'package:my_life/features/settings/presentation/cloud_sync_page.dart';
import 'package:my_life/features/sync/data/background_sync.dart';
import 'package:my_life/features/sync/domain/sync_models.dart';

void main() {
  testWidgets('云同步页：后台诊断展示；清除配置凭据但保留同步密钥', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final kv = MemoryKeyValueStore();
    final clock = FakeClock(DateTime(2026, 12, 20, 2));
    final s = AppServices(db: db, clock: clock, aiStore: MemoryKeyValueStore(), syncStore: kv);
    final store = CloudSyncStore(kv);
    final key = SyncKeyCodec.encode(SyncKeyCodec.generateBytes());
    await tester.runAsync(() async {
      await store.saveConfig(const CloudSyncConfig(
        enabled: true,
        provider: 'webdav',
        webdavUrl: 'http://127.0.0.1:1',
        webdavPath: 'mylife/latest.backup',
        webdavUsername: 'u',
      ));
      await store.writeSecret(CloudSyncStore.webdavPasswordKey, 'pw');
      await store.writeSyncKey(key);
      await BackgroundSyncDiagnostics(db, clock).recordFailure(Exception('offline'));
      await store.saveLastConflicts(const [
        SyncConflict(table: 'transaction', localKey: '1', gid: 'g-1', fields: ['note'], winner: 'local', kind: 'field', localRev: 3, remoteRev: 2, remoteDeviceId: 'device-a', occurredAt: 0),
      ]);
    });
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(theme: buildPaperTheme(c: paperLight, brightness: Brightness.light), home: const CloudSyncPage()),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('已开启'), findsOneWidget);
    expect(find.textContaining('••••'), findsOneWidget);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('后台周期同步（WorkManager）'), 200, scrollable: scrollable);
    expect(find.textContaining('最近后台错误：Exception: offline'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('最近同步冲突（1）'), 200, scrollable: scrollable);
    expect(find.text('最近同步冲突（1）'), findsOneWidget);
    await tester.tap(find.text('查看冲突详情'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('同步冲突详情（1）'), findsOneWidget);
    expect(find.textContaining('冲突字段：note'), findsOneWidget);
    expect(find.textContaining('保留：本机版本'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.scrollUntilVisible(find.text('清除同步配置与凭据'), 200, scrollable: scrollable);
    await tester.tap(find.text('清除同步配置与凭据'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('清除云同步配置与凭据？'), findsOneWidget);
    await tester.tap(find.text('确认清除'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已清除云同步配置与凭据'), findsOneWidget);
    final cfg = await store.loadConfig();
    expect(cfg.enabled, isFalse);
    expect(cfg.webdavUrl, isEmpty);
    expect(await store.readWebdavPassword(), isNull);
    expect(await store.readGithubToken(), isNull);
    expect(await store.readGiteeToken(), isNull);
    expect(await store.readPassphrase(), isNull);
    expect(await store.lastUploadAt(), isNull);
    expect(await store.readSyncKey(), key);
    await tester.runAsync(() async => s.dispose());
  });
}
