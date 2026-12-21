import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_diagnostics.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/widgets.dart';

/// S-06 关于 / 开源许可：版本号、MIT 协议、第三方依赖许可、隐私说明。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Scaffold(
      backgroundColor: t.colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            PageHeader(title: AppStrings.of(context).tr('关于'), showBack: true),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                children: [
                  PaperCard(
                    child: Column(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: t.accentGradient,
                          ),
                          child: Center(child: Text('生', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: t.colors.onAccent))),
                        ),
                        const SizedBox(height: 10),
                        Text(AppStrings.of(context).tr('生活管理 App'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 4),
                        Text(AppStrings.of(context).tr('版本 1.0.1 · MIT 开源'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('开源协议'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 6),
                        Text(AppStrings.of(context).tr('MIT 协议；第三方依赖许可（Apache-2.0 等）见许可列表，分发时保留 LICENSE / NOTICE。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => showLicensePage(
                            context: context,
                            applicationName: '生活管理 App',
                            applicationVersion: '1.0.1',
                          ),
                          child: Text(AppStrings.of(context).tr('查看第三方许可')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.of(context).tr('诊断日志'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 6),
                        Text(AppStrings.of(context).tr('仅本机内存保存最近 500 条运行诊断，不含 API Key/令牌；可复制用于反馈。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            OutlinedButton(
                              onPressed: () => _showDiagnostics(context),
                              child: Text(AppStrings.of(context).tr('查看诊断日志')),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () => AppDiagnostics.instance.clear(),
                              child: Text(AppStrings.of(context).tr('清空')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Text(AppStrings.of(context).tr('本 App 本地优先：默认纯本地数据；AI 与云同步为可选能力（M2），账号与权限操作绝不由 AI 执行。'), style: TextStyle(fontSize: 12, color: t.colors.hint)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDiagnostics(BuildContext context) {
    final text = AppDiagnostics.instance.exportText();
    final l10n = AppStrings.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('诊断日志')),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(text.isEmpty ? l10n.tr('暂无诊断日志') : text, style: const TextStyle(fontSize: 11)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.tr('关闭'))),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(l10n.tr('复制诊断日志')),
          ),
        ],
      ),
    );
  }
}
