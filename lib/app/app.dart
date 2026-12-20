import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/theme/tokens.dart';
import '../features/ocr/data/share_intent_service.dart';
import 'app_lock.dart';
import 'app_scope.dart';
import 'perf_frames.dart';
import 'router.dart';

class MyLifeApp extends StatefulWidget {
  const MyLifeApp({super.key, required this.services, this.initialLockEnabled});

  final AppServices services;

  /// 启动引导预读的应用锁开关：避免首帧出现黑色加载遮罩。
  final bool? initialLockEnabled;

  @override
  State<MyLifeApp> createState() => _MyLifeAppState();
}

class _MyLifeAppState extends State<MyLifeApp> with WidgetsBindingObserver {
  late final GoRouter _router = buildRouter();
  final ShareIntentService _share = ShareIntentService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      StartupTrace.mark('first_frame');
      unawaited(_loadLanguage());
      widget.services.reminders.bootstrapOnStart();
      unawaited(widget.services.attachments.cleanupPreviews());
      unawaited(widget.services.autoSync.onAppStart());
      final path = await _share.takeInitialImage();
      if (path != null) _openSharedImage(path);
    });
    _share.listen(_openSharedImage);
  }

  Future<void> _loadLanguage() async {
    try {
      final v = await widget.services.appSettings.language();
      widget.services.language.value = v;
    } catch (_) {}
  }

  void _openSharedImage(String path) {
    if (!mounted) return;
    _router.push('/ocr?image=${Uri.encodeQueryComponent(path)}');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final resumed = state == AppLifecycleState.resumed;
    widget.services.autoSync.setForeground(resumed);
    if (resumed) unawaited(widget.services.reminders.ensureBackgroundRegistered());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: widget.services,
      child: ValueListenableBuilder<String>(
        valueListenable: widget.services.language,
        builder: (context, language, _) => ValueListenableBuilder<ThemeMode>(
          valueListenable: widget.services.themeMode,
          builder: (context, mode, _) {
            final locale = switch (language) {
              'zh' => const Locale('zh', 'CN'),
              'en' => const Locale('en'),
              _ => null,
            };
            return MaterialApp.router(
              title: '生活管理',
              debugShowCheckedModeBanner: false,
              theme: buildPaperTheme(c: paperLight, brightness: Brightness.light),
              darkTheme: buildPaperTheme(c: paperDark, brightness: Brightness.dark),
              themeMode: mode,
              routerConfig: _router,
              builder: (context, child) => AppLockGate(lock: widget.services.appLock, initialEnabled: widget.initialLockEnabled, child: child ?? const SizedBox.shrink()),
              locale: locale,
              supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
              localizationsDelegates: [AppStrings.delegate, ...GlobalMaterialLocalizations.delegates],
            );
          },
        ),
      ),
    );
  }
}
