import 'package:material_ui/material_ui.dart';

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
            const PageHeader(title: '关于', showBack: true),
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
                        Text('生活管理 App', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 4),
                        Text('版本 0.1.0 · MIT 开源', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('开源协议', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.colors.text)),
                        const SizedBox(height: 6),
                        Text('MIT 协议；第三方依赖许可（Apache-2.0 等）见许可列表，分发时保留 LICENSE / NOTICE。', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => showLicensePage(
                            context: context,
                            applicationName: '生活管理 App',
                            applicationVersion: '0.1.0',
                          ),
                          child: const Text('查看第三方许可'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PaperCard(
                    child: Text('本 App 本地优先：默认纯本地数据；AI 与云同步为可选能力（M2），账号与权限操作绝不由 AI 执行。', style: TextStyle(fontSize: 12, color: t.colors.hint)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
