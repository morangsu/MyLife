import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/clock/clock.dart';
import '../core/app_diagnostics.dart';
import '../core/theme/tokens.dart';
import '../features/settings/data/db_encryption_service.dart';
import 'app.dart';
import 'app_scope.dart';
import 'perf_frames.dart';

/// 启动引导：先渲染首帧（与原生 splash 同色 <1 帧），随后异步打开 DB、预热查询、
/// 创建 AppServices 并预读应用锁开关，完成后再进入 MyLifeApp。
/// 避免在首帧前阻塞在安全存储/数据库/path_provider 等平台调用上。
class MyLifeBootstrapApp extends StatefulWidget {
  const MyLifeBootstrapApp({super.key});

  @override
  State<MyLifeBootstrapApp> createState() => _MyLifeBootstrapAppState();
}

class _MyLifeBootstrapAppState extends State<MyLifeBootstrapApp> {
  AppServices? _services;
  bool _lockEnabled = false;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => StartupTrace.mark('bootstrap_first_frame'));
    _init();
  }

  Future<void> _init() async {
    if (_busy) return;
    _busy = true;
    try {
      final db = await openAppDatabase();
      StartupTrace.mark('db_opened');
      final services = AppServices(db: db, clock: const SystemClock());
      StartupTrace.mark('services_ready');
      AppDiagnostics.instance.add('bootstrap', 'services_ready');
      // 预热 DB isolate / 迁移 / 校验，同时并行预读应用锁开关
      final warm = db.customSelect('SELECT 1').get();
      final lockFuture = services.appLock.isEnabled().then<bool>((v) => v, onError: (_) => false);
      await warm;
      StartupTrace.mark('db_warmed');
      var lockEnabled = false;
      try {
        lockEnabled = await lockFuture;
      } catch (e, st) {
        AppDiagnostics.instance.recordError('bootstrap', e, st, message: 'app lock prefetch failed');
      }
      StartupTrace.mark('lock_prefetched');
      if (!mounted) return;
      setState(() {
        _services = services;
        _lockEnabled = lockEnabled;
        _error = null;
      });
    } catch (e, st) {
      AppDiagnostics.instance.recordError('bootstrap', e, st, message: 'bootstrap init failed');
      if (mounted) setState(() => _error = e);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _services;
    if (services != null) {
      return MyLifeApp(services: services, initialLockEnabled: _lockEnabled);
    }
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final paper = brightness == Brightness.dark ? paperDark : paperLight;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPaperTheme(c: paper, brightness: brightness),
      home: Scaffold(
        backgroundColor: paper.bg,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.favorite_outline, size: 44, color: paper.accent),
                const SizedBox(height: 12),
                Text('生活管理', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: paper.text)),
                const SizedBox(height: 14),
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text('初始化失败：${_error}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: paper.danger)),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _init, child: const Text('重试')),
                ] else
                  SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: paper.accent)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
