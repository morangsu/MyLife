import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_scope.dart';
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
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const PageHeader(title: '设置', showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('外观', style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<ThemeMode>(
                          valueListenable: s.themeMode,
                          builder: (context, mode, _) => Wrap(
                            spacing: 8,
                            children: [
                              PaperPill(label: '跟随系统', selected: mode == ThemeMode.system, onTap: () => s.themeMode.value = ThemeMode.system),
                              PaperPill(label: '浅色', selected: mode == ThemeMode.light, onTap: () => s.themeMode.value = ThemeMode.light),
                              PaperPill(label: '深色', selected: mode == ThemeMode.dark, onTap: () => s.themeMode.value = ThemeMode.dark),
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
                        _row(context, t, '记账与分类', '分类 / 预算 / 报表', () => context.push('/categories')),
                        _row(context, t, '预算', '月度与分类预算', () => context.push('/budgets')),
                        _row(context, t, '报表统计', '收支 / 占比 / 净额', () => context.push('/reports')),
                        _row(context, t, '信用卡', '卡片 / 账单 / 还款', () => context.push('/credit')),
                        _row(context, t, '订阅管理', '到期仅提醒 / 确认续费才入账', () => context.push('/subscriptions')),
                        _row(context, t, '保险管理', '保费支出 + 保单信息 / 保额 / 保障期间', () => context.push('/insurance')),
                        _row(context, t, '发票管理', 'OCR 识别的发票 / 发票号 / 销售方 / 税额', () => context.push('/invoices')),
                        _row(context, t, '提醒与权限', '通知权限 / 精确提醒 / 立即检查', () => context.push('/reminders')),
                        _row(context, t, '回收站', '30 天内可恢复 / 彻底删除', () => context.push('/trash')),
                        _row(context, t, '标签管理', '重命名 / 删除同步', () => context.push('/tags')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: [
                        _row(context, t, '数据与备份', '导出 / 恢复本地备份', () => context.push('/settings/backup')),
                        _row(context, t, '应用锁', _appLockEnabled ? '已开启：启动 / 切回需生物识别或设备密码' : '未开启：启动 App 时验证生物识别或设备密码', _toggleAppLock),
                        _row(
                          context,
                          t,
                          'AI 助手',
                          _aiEnabled ? '对话记账 / 整理 / 写日记 / 检索 · 可撤销' : 'AI 未启用（到 AI 设置开启）',
                          () => context.push('/ai'),
                          enabled: _aiEnabled,
                        ),
                        _row(
                          context,
                          t,
                          'AI 设置',
                          _aiEnabled ? '开关 / 后端 / 模型 / API Key / 可读范围' : 'AI 未启用 · 在此开启',
                          () => context.push('/ai/settings'),
                        ),
                        _row(
                          context,
                          t,
                          'AI 审计日志',
                          '记录 AI 写入 / 回滚（按字段白名单与副作用）',
                          () => context.push('/ai/audit'),
                          enabled: _aiEnabled,
                        ),
                        _row(context, t, '语义索引', 'BGE 端侧向量 · 重建索引', () => context.push('/semantic')),
                        _row(context, t, '本地加密', 'SQLCipher · 密钥由系统安全存储托管', () => context.push('/settings/encryption')),
                        _row(context, t, '云同步', 'WebDAV / GitHub / Gitee · 上传前加密', () => context.push('/settings/cloud-sync')),
                        _row(context, t, '关于 / 开源许可', '版本与许可', () => context.push('/settings/about')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导出（只读）', style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(onPressed: () => _export(ExportFormat.csv), child: const Text('导出 CSV')),
                            OutlinedButton(onPressed: () => _export(ExportFormat.markdown), child: const Text('导出 Markdown')),
                            OutlinedButton(onPressed: () => _export(ExportFormat.beancount), child: const Text('导出 Beancount')),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text('写入应用文档 exports/ 并弹出预览，可复制全文；仅含活跃数据，不含回收站。', style: TextStyle(fontSize: 11, color: t.colors.hint)),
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

  Widget _row(BuildContext context, PaperTheme t, String title, String sub, VoidCallback onTap, {bool enabled = true}) {
    return InkWell(
      onTap: enabled ? onTap : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('AI 未启用，可到「AI 设置」开启'))),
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
