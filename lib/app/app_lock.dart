import 'dart:async';

import 'package:flutter/services.dart' show SystemNavigator;
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/database/app_settings_service.dart';
import '../core/security/screen_security.dart';

/// 生物识别 / 设备凭证应用锁（优化 10）：开关只保存在本机 AppSettings（不入备份/云）。
class AppLockService {
  final AppSettingsService settings;
  final Future<bool> Function()? isSupportedOverride;
  final Future<bool> Function({required String reason})? authenticateOverride;
  final LocalAuthentication _auth = LocalAuthentication();
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  AppLockService(this.settings, {this.isSupportedOverride, this.authenticateOverride});

  static const String enabledKey = 'app_lock_enabled';

  Future<bool> isEnabled() => settings.getBool(enabledKey);

  Future<bool> isSupported() async {
    try {
      if (isSupportedOverride != null) return await isSupportedOverride!();
      final biometrics = await _auth.canCheckBiometrics;
      final supported = await _auth.isDeviceSupported();
      return biometrics || supported;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate({String reason = '解锁生活管理'}) async {
    try {
      if (authenticateOverride != null) return await authenticateOverride!(reason: reason);
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  /// 开启：要求设备支持并通过一次验证；成功后通知界面刷新。
  Future<bool> enable() async {
    if (!await isSupported()) return false;
    if (!await authenticate(reason: '验证以开启应用锁')) return false;
    await settings.setBool(enabledKey, true);
    revision.value++;
    return true;
  }

  /// 关闭：同样需要验证，防止他人关闭。
  Future<bool> disable() async {
    if (!await authenticate(reason: '验证以关闭应用锁')) return false;
    await settings.setBool(enabledKey, false);
    revision.value++;
    return true;
  }
}

/// 应用锁闸门：开启时启动与切回前台需验证通过后才显示子界面。
class AppLockGate extends StatefulWidget {
  final AppLockService lock;
  final Widget child;

  /// 启动时已由引导页预读的开关（非 null 时跳过首帧 DB 查询，避免黑色加载遮罩）。
  final bool? initialEnabled;
  const AppLockGate({super.key, required this.lock, required this.child, this.initialEnabled});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool? _enabled;
  bool _unlocked = false;
  bool _authenticating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lock.revision.addListener(_onLockChanged);
    if (widget.initialEnabled != null) {
      _enabled = widget.initialEnabled;
      unawaited(ScreenSecurity.setSecure(_enabled == true));
      if (_enabled == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _prompt();
        });
      }
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    widget.lock.revision.removeListener(_onLockChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onLockChanged() {
    _load();
  }

  Future<void> _load() async {
    final was = _enabled;
    final en = await widget.lock.isEnabled();
    unawaited(ScreenSecurity.setSecure(en));
    if (!mounted) return;
    setState(() {
      _enabled = en;
      if (!en) {
        _unlocked = false;
      } else if (was == null) {
        _unlocked = false;
      } else if (was == false) {
        // 刚在设置里验证并开启：本次前台不重复弹验证，切后台后再上锁
        _unlocked = true;
      }
    });
    if (en && was == null) _prompt();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_enabled == true && _unlocked) {
        setState(() => _unlocked = false);
      }
    } else if (state == AppLifecycleState.resumed && _enabled == true && !_unlocked && !_authenticating) {
      _prompt();
    }
  }

  Future<void> _prompt() async {
    if (_authenticating) return;
    setState(() => _authenticating = true);
    final ok = await widget.lock.authenticate();
    if (!mounted) return;
    setState(() {
      _authenticating = false;
      if (ok) _unlocked = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_enabled == null) {
      return const ColoredBox(color: Color(0xFF111111), child: Center(child: CircularProgressIndicator()));
    }
    if (_enabled == false || _unlocked) return widget.child;
    return _LockScreen(authenticating: _authenticating, onUnlock: _prompt);
  }
}

class _LockScreen extends StatelessWidget {
  final bool authenticating;
  final VoidCallback onUnlock;
  const _LockScreen({required this.authenticating, required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48, color: Color(0xFFFFE082)),
                const SizedBox(height: 12),
                const Text('已开启应用锁', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFFFFFFFF))),
                const SizedBox(height: 6),
                const Text('需要生物识别或设备密码解锁', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Color(0xFFBDBDBD))),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: authenticating ? null : onUnlock,
                  child: Text(authenticating ? '验证中…' : '解锁'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => SystemNavigator.pop(),
                  child: const Text('退出 App', style: TextStyle(color: Color(0xFFBDBDBD))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
