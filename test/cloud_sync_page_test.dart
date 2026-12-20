import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_scope.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/database.dart';
import 'package:my_life/core/theme/tokens.dart';
import 'package:my_life/features/ai_assist/data/ai_config_store.dart';
import 'package:my_life/features/settings/data/sync_key_codec.dart';
import 'package:my_life/features/settings/presentation/cloud_sync_page.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  testWidgets('S-05 云同步页：随机同步密钥/二维码/复制/导入；WebDAV/GitHub/Gitee 配置与操作按钮', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.memory();
    final s = AppServices(db: db, clock: FakeClock(DateTime(2026, 12, 18, 12)), aiStore: MemoryKeyValueStore(), syncStore: MemoryKeyValueStore());
    await tester.pumpWidget(AppScope(
      services: s,
      child: MaterialApp(theme: buildPaperTheme(c: paperLight, brightness: Brightness.light), home: const CloudSyncPage()),
    ));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('随机密钥 + AES-256-GCM 端侧加密'), findsWidgets);
    expect(find.textContaining('未开启'), findsOneWidget);
    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.length, 2, reason: '云同步总开关 + 自动同步开关');
    final sw = switches.first;
    expect(sw.value, isFalse);
    expect(switches[1].value, isTrue, reason: '自动同步默认开启');
    expect(sw.onChanged, isNotNull);
    expect(find.text('WebDAV'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Gitee'), findsOneWidget);
    expect(find.textContaining('仅存本机系统安全存储'), findsOneWidget);
    expect(find.text('同步密钥（应用生成 · 256-bit）'), findsOneWidget);
    for (final b in ['显示密钥', '显示二维码', '复制密钥', '扫码导入', '粘贴导入', '重新生成']) {
      expect(find.text(b), findsOneWidget, reason: b);
    }
    expect(find.textContaining('••••'), findsOneWidget);
    expect(tester.widgetList<SelectableText>(find.byType(SelectableText)).map((w) => w.data ?? '').where((d) => d.contains('mylife-sync-key:v1:')), isEmpty);
    await tester.ensureVisible(find.text('显示密钥'));
    await tester.tap(find.text('显示密钥'));
    await tester.pump(const Duration(milliseconds: 200));
    final keyDisplay = tester.widgetList<SelectableText>(find.byType(SelectableText)).map((w) => w.data ?? '').where((d) => d.contains('mylife-sync-key:v1:')).toList();
    expect(keyDisplay, isNotEmpty);
    expect(find.text('隐藏密钥'), findsOneWidget);
    // 二维码弹窗
    await tester.ensureVisible(find.text('显示二维码'));
    await tester.tap(find.text('显示二维码'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 300));
    // 粘贴导入合法密钥：确认后替换本机密钥
    final imported = SyncKeyCodec.encode(SyncKeyCodec.generateBytes());
    expect(imported, isNot(keyDisplay.first.replaceAll(RegExp(r'\s+'), '')));
    await tester.tap(find.text('粘贴导入'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), imported);
    await tester.tap(find.text('下一步'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('导入同步密钥？'), findsOneWidget);
    await tester.tap(find.text('导入'));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已导入同步密钥'), findsOneWidget);
    final after = tester.widgetList<SelectableText>(find.byType(SelectableText)).map((w) => w.data ?? '').where((d) => d.contains('mylife-sync-key:v1:')).join().replaceAll(RegExp(r'\s+'), '');
    expect(after, imported);
    // 服务商字段
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('WebDAV 地址'), 150, scrollable: scrollable);
    await tester.tap(find.text('GitHub'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.scrollUntilVisible(find.text('仓库（owner/repo）'), 150, scrollable: scrollable);
    expect(find.text('仓库（owner/repo）'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Personal Access Token'), 150, scrollable: scrollable);
    await tester.scrollUntilVisible(find.text('Gitee'), -150, scrollable: scrollable);
    await tester.tap(find.text('Gitee'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.scrollUntilVisible(find.textContaining('私人令牌'), 150, scrollable: scrollable);
    await tester.scrollUntilVisible(find.text('上传加密备份'), 150, scrollable: scrollable);
    expect(find.text('上传加密备份'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('合并恢复'), 150, scrollable: scrollable);
    await tester.scrollUntilVisible(find.text('覆盖恢复'), 150, scrollable: scrollable);
    expect(find.textContaining('旧版口令恢复'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('清除同步配置与凭据'), 150, scrollable: scrollable);
    expect(find.text('清除同步配置与凭据'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('后台周期同步（WorkManager）'), -150, scrollable: scrollable);
    expect(find.text('后台周期同步（WorkManager）'), findsOneWidget);
    await tester.runAsync(() async => s.dispose());
  });
}
