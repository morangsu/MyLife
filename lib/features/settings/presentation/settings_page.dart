import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
import '../../../core/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';
import '../data/export_service.dart';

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

  Future<void> _export(ExportFormat format) async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('导出明文 ${format.name}？'),
        content: const Text('导出文件为明文（CSV / Markdown / Beancount），写入应用文档 exports/，可被复制或分享；仅含活跃数据。请确认这是你想要的文件形式。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('仍要导出明文')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final file = await s.export.exportToFile(format);
      final content = await file.readAsString();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('已导出 \${format.name}'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText('文件：\${file.path}', style: const TextStyle(fontSize: 11)),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(content.length > 3000 ? '\${content.substring(0, 3000)}…' : content, style: const TextStyle(fontSize: 11)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: content));
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制导出内容到剪贴板')));
              },
              child: const Text('复制全文'),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final s = context.services;
    final l10n = AppStrings.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: l10n.t('settings.title'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.t('settings.appearance'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<ThemeMode>(
                          valueListenable: s.themeMode,
                          builder: (context, mode, _) => Wrap(
                            spacing: 8,
                            children: [
                              PaperPill(label: l10n.t('settings.system'), selected: mode == ThemeMode.system, onTap: () => s.themeMode.value = ThemeMode.system),
                              PaperPill(label: l10n.t('settings.light'), selected: mode == ThemeMode.light, onTap: () => s.themeMode.value = ThemeMode.light),
                              PaperPill(label: l10n.t('settings.dark'), selected: mode == ThemeMode.dark, onTap: () => s.themeMode.value = ThemeMode.dark),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.t('settings.language'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<String>(
                          valueListenable: s.language,
                          builder: (context, lang, _) => Wrap(
                            spacing: 8,
                            children: [
                              PaperPill(label: l10n.t('settings.langSystem'), selected: lang == 'system', onTap: () => _setLanguage(s, 'system')),
                              PaperPill(label: l10n.t('settings.langZh'), selected: lang == 'zh', onTap: () => _setLanguage(s, 'zh')),
                              PaperPill(label: l10n.t('settings.langEn'), selected: lang == 'en', onTap: () => _setLanguage(s, 'en')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: [
                        _row(context, t, l10n.t('settings.section.ledger'), l10n.t('settings.section.ledgerSub'), () => context.push('/categories')),
                        _row(context, t, l10n.t('settings.budget'), l10n.t('settings.budgetSub'), () => context.push('/budgets')),
                        _row(context, t, l10n.t('settings.reports'), l10n.t('settings.reportsSub'), () => context.push('/reports')),
                        _row(context, t, l10n.t('settings.credit'), l10n.t('settings.creditSub'), () => context.push('/credit')),
                        _row(context, t, l10n.t('settings.subs'), l10n.t('settings.subsSub'), () => context.push('/subscriptions')),
                        _row(context, t, l10n.t('settings.ins'), l10n.t('settings.insSub'), () => context.push('/insurance')),
                        _row(context, t, l10n.t('settings.inv'), l10n.t('settings.invSub'), () => context.push('/invoices')),
                        _row(context, t, l10n.t('settings.reminders'), l10n.t('settings.remindersSub'), () => context.push('/reminders')),
                        _row(context, t, l10n.t('settings.trash'), l10n.t('settings.trashSub'), () => context.push('/trash')),
                        _row(context, t, l10n.t('settings.tags'), l10n.t('settings.tagsSub'), () => context.push('/tags')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: [
                        _row(context, t, l10n.t('settings.data'), l10n.t('settings.dataSub'), () => context.push('/settings/backup')),
                        _row(context, t, l10n.t('settings.appLock'), l10n.t(_appLockEnabled ? 'settings.appLockOn' : 'settings.appLockOff'), _toggleAppLock),
                        _row(
                          context,
                          t,
                          l10n.t('settings.ai'),
                          l10n.t(_aiEnabled ? 'settings.aiSubOn' : 'settings.aiSubOff'),
                          () => context.push('/ai'),
                          enabled: _aiEnabled,
                        ),
                        _row(
                          context,
                          t,
                          l10n.t('settings.aiSettings'),
                          l10n.t(_aiEnabled ? 'settings.aiSettingsSubOn' : 'settings.aiSettingsSubOff'),
                          () => context.push('/ai/settings'),
                        ),
                        _row(
                          context,
                          t,
                          l10n.t('settings.aiAudit'),
                          l10n.t('settings.aiAuditSub'),
                          () => context.push('/ai/audit'),
                          enabled: _aiEnabled,
                        ),
                        _row(context, t, l10n.t('settings.semantic'), l10n.t('settings.semanticSub'), () => context.push('/semantic')),
                        _row(context, t, l10n.t('settings.encryption'), l10n.t('settings.encryptionSub'), () => context.push('/settings/encryption')),
                        _row(context, t, l10n.t('settings.cloud'), l10n.t('settings.cloudSub'), () => context.push('/settings/cloud-sync')),
                        _row(context, t, l10n.t('settings.about'), l10n.t('settings.aboutSub'), () => context.push('/settings/about')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.t('settings.exportTitle'), style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(onPressed: () => _export(ExportFormat.csv), child: Text(l10n.t('settings.exportCsv'))),
                            OutlinedButton(onPressed: () => _export(ExportFormat.markdown), child: Text(l10n.t('settings.exportMd'))),
                            OutlinedButton(onPressed: () => _export(ExportFormat.beancount), child: Text(l10n.t('settings.exportBc'))),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(l10n.t('settings.exportNote'), style: TextStyle(fontSize: 11, color: t.colors.hint)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setLanguage(AppServices s, String code) async {
    s.language.value = code;
    try {
      await s.appSettings.setLanguage(code);
    } catch (_) {}
  }

  Widget _row(BuildContext context, PaperTheme t, String title, String sub, VoidCallback onTap, {bool enabled = true}) {
    return InkWell(
      onTap: enabled ? onTap : () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).t('settings.aiDisabledSnack')))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: enabled ? t.colors.text : t.colors.hint)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(fontSize: 12, color: t.colors.hint)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: enabled ? t.colors.text3 : t.colors.hint),
          ],
        ),
      ),
    );
  }
}
