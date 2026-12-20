import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_life/app/app_lock.dart';
import 'package:my_life/core/clock/clock.dart';
import 'package:my_life/core/database/app_settings_service.dart';
import 'package:my_life/core/database/database.dart';

void main() {
  test('AppLockService：默认关；不支持或验证失败不开启；开启/关闭需验证', () async {
    final db = AppDatabase.memory();
    final settings = AppSettingsService(db, FakeClock(DateTime(2026, 12, 18)));
    var supported = false;
    var authOk = false;
    final lock = AppLockService(settings, isSupportedOverride: () async => supported, authenticateOverride: ({required String reason}) async => authOk);
    expect(await lock.isEnabled(), isFalse);
    expect(await lock.enable(), isFalse);
    expect(await lock.isEnabled(), isFalse);
    supported = true;
    expect(await lock.enable(), isFalse);
    expect(await lock.isEnabled(), isFalse);
    authOk = true;
    expect(await lock.enable(), isTrue);
    expect(await lock.isEnabled(), isTrue);
    expect(lock.revision.value, 1);
    authOk = false;
    expect(await lock.disable(), isFalse);
    expect(await lock.isEnabled(), isTrue);
    authOk = true;
    expect(await lock.disable(), isTrue);
    expect(await lock.isEnabled(), isFalse);
    expect(lock.revision.value, 2);
    await db.close();
  });

  testWidgets('AppLockGate：关闭显示子界面；开启后需验证；切后台再回前台重新上锁', (tester) async {
    final db = AppDatabase.memory();
    final settings = AppSettingsService(db, FakeClock(DateTime(2026, 12, 18)));
    var authOk = false;
    var authCalls = 0;
    final lock = AppLockService(settings, isSupportedOverride: () async => true, authenticateOverride: ({required String reason}) async {
      authCalls++;
      return authOk;
    });
    await tester.pumpWidget(MaterialApp(home: AppLockGate(lock: lock, child: const Scaffold(body: Text('首页内容')))));
    await tester.pumpAndSettle();
    expect(find.text('首页内容'), findsOneWidget);
    // 开启（设置里验证通过 → 本次前台不重复提示）
    authOk = true;
    expect(await lock.enable(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('首页内容'), findsOneWidget);
    // 切后台 → 上锁；回前台验证失败保持锁定
    authOk = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('已开启应用锁'), findsOneWidget);
    expect(find.text('首页内容'), findsNothing);
    expect(authCalls, greaterThan(0));
    // 点解锁，验证通过后显示子界面
    authOk = true;
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    expect(find.text('首页内容'), findsOneWidget);
    // 关闭后直接显示
    expect(await lock.disable(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('首页内容'), findsOneWidget);
    await db.close();
  });

  testWidgets('AppLockGate：启动预读 initialEnabled 不阻塞首帧（false 直接显示内容；true 立即显示锁屏）', (tester) async {
    final db = AppDatabase.memory();
    final settings = AppSettingsService(db, FakeClock(DateTime(2026, 12, 18)));
    final lock = AppLockService(settings, isSupportedOverride: () async => true, authenticateOverride: ({required String reason}) async => false);
    await tester.pumpWidget(MaterialApp(home: AppLockGate(lock: lock, initialEnabled: false, child: const Scaffold(body: Text('首页内容')))));
    await tester.pump();
    expect(find.text('首页内容'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: AppLockGate(lock: lock, initialEnabled: true, child: const Scaffold(body: Text('首页内容')))));
    await tester.pump();
    expect(find.text('已开启应用锁'), findsOneWidget);
    expect(find.text('首页内容'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
