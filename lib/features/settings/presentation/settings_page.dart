import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/export_service.dart';

part 'settings_page_sections.dart';

/// S-01 设置首页：通用（外观）/ 记账与数据 / AI 助手（M2）/ 隐私与权限 / 关于。
/// AI 未启用时 AI 组（AI 助手 / AI 审计日志）置灰不可用；AI 设置保持可进入以便重新开启。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppServices? _s;
  bool _aiEnabled = true;
  bool _appLockEnabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.services;
    if (_s != s) {
      _s?.revision.removeListener(_reload);
      _s = s;
      s.revision.addListener(_reload);
      _load(s);
    }
  }

  Future<void> _load(AppServices s) async {
    var enabled = true;
    try {
      enabled = (await s.aiConfigStore.loadConfig()).enabled;
    } catch (_) {
      enabled = true;
    }
    var lock = false;
    try {
      lock = await s.appLock.isEnabled();
    } catch (_) {
      lock = false;
    }
    if (!mounted) return;
    setState(() {
      _aiEnabled = enabled;
      _appLockEnabled = lock;
    });
  }

  Future<void> _toggleAppLock() async {
    final s = _s!;
    try {
      final ok = _appLockEnabled ? await s.appLock.disable() : await s.appLock.enable();
      if (!mounted) return;
      if (ok) setState(() => _appLockEnabled = !_appLockEnabled);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? (_appLockEnabled ? '应用锁已开启' : '应用锁已关闭') : '设备不支持生物识别/锁屏或验证未通过，未更改应用锁'),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('应用锁操作失败：$e')));
    }
  }

  void _reload() {
    final s = _s;
    if (s != null) _load(s);
  }

  @override
  void dispose() {
    _s?.revision.removeListener(_reload);
    super.dispose();
  }

  Future<void> _export(ExportFormat format) => exportImpl(format);

  @override
  Widget build(BuildContext context) => buildPageImpl(context);

  Future<void> _setLanguage(AppServices s, String code) => setLanguageImpl(s, code);

  Widget _row(BuildContext context, PaperTheme t, String title, String sub, VoidCallback onTap, {bool enabled = true}) =>
      rowImpl(context, t, title, sub, onTap, enabled: enabled);
}
