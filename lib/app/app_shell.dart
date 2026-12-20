import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/tokens.dart';

/// 应用外壳：五 Tab（记账 / 回本 / 时间轴（居中）/ 待办 / 日记），悬浮玻璃底栏。
/// 性能：不使用 BackdropFilter 实时模糊（滚动时逐帧重算 blurred backdrop 的 raster 开销大），
/// 改为高不透明度暖玻璃底色 + 细边框，视觉近似且无 GPU 模糊成本。
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _dests = [
    (label: '记账', icon: Icons.account_balance_wallet_outlined, active: Icons.account_balance_wallet),
    (label: '回本', icon: Icons.autorenew_outlined, active: Icons.autorenew),
    (label: '时间轴', icon: Icons.timeline_outlined, active: Icons.timeline),
    (label: '待办', icon: Icons.check_box_outlined, active: Icons.check_box),
    (label: '日记', icon: Icons.menu_book_outlined, active: Icons.menu_book),
  ];

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final barColor = Color.alphaBlend(t.colors.bg.withValues(alpha: 0.86), t.colors.surface).withValues(alpha: 0.97);
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.colors.glassBorder),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: NavigationBar(
                height: 64,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                destinations: [
                  for (final d in _dests)
                    NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.active),
                      label: d.label,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
