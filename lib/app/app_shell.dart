import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/theme/tokens.dart';

/// 应用外壳：手机底部导航；宽屏（>=1200dp）切换为左侧 NavigationRail（平板/大屏）。
/// 性能：底部栏不使用 BackdropFilter 实时模糊，改为高不透明度暖玻璃底色 + 细边框。
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _dests = [
    (key: 'nav.ledger', icon: Icons.account_balance_wallet_outlined, active: Icons.account_balance_wallet),
    (key: 'nav.profit', icon: Icons.autorenew_outlined, active: Icons.autorenew),
    (key: 'nav.timeline', icon: Icons.timeline_outlined, active: Icons.timeline),
    (key: 'nav.todo', icon: Icons.check_box_outlined, active: Icons.check_box),
    (key: 'nav.journal', icon: Icons.menu_book_outlined, active: Icons.menu_book),
  ];

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final l10n = AppStrings.of(context);
    final labels = [for (final d in _dests) l10n.t(d.key)];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1200;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                SafeArea(
                  child: Semantics(
                    container: true,
                    label: l10n.locale.languageCode == 'en' ? 'Main navigation' : '主导航',
                    child: NavigationRail(
                      selectedIndex: shell.currentIndex,
                      onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                      labelType: NavigationRailLabelType.all,
                      backgroundColor: t.colors.surface,
                      destinations: [
                        for (var i = 0; i < _dests.length; i++)
                          NavigationRailDestination(
                            icon: Tooltip(message: labels[i], child: Icon(_dests[i].icon)),
                            selectedIcon: Tooltip(message: labels[i], child: Icon(_dests[i].active)),
                            label: Text(labels[i]),
                          ),
                      ],
                    ),
                  ),
                ),
                VerticalDivider(width: 1, color: t.colors.border),
                Expanded(child: shell),
              ],
            ),
          );
        }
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
                  child: Semantics(
                    container: true,
                    label: l10n.locale.languageCode == 'en' ? 'Main navigation' : '主导航',
                    child: NavigationBar(
                      height: 64,
                      backgroundColor: Colors.transparent,
                      surfaceTintColor: Colors.transparent,
                      elevation: 0,
                      selectedIndex: shell.currentIndex,
                      onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                      destinations: [
                        for (var i = 0; i < _dests.length; i++)
                          NavigationDestination(
                            icon: Icon(_dests[i].icon),
                            selectedIcon: Icon(_dests[i].active),
                            label: labels[i],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
