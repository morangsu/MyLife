import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// 通用卡片：surface 底 + 1px cardLine 描边 + 低对比阴影（与 HTML 参考 .card 对齐）。
class PaperCard extends StatelessWidget {
  const PaperCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius,
    this.color,
    this.onTap,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;
  final Color? color;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final r = radius ?? t.radii.lg;
    final box = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? t.colors.surface,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: t.colors.cardLine),
        boxShadow: t.shadow1,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(r),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

/// 顶部标题区：标题 + 可选副标题 + 右侧动作。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showBack = false,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 12),
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (showBack)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                color: t.colors.text2,
                tooltip: '返回',
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      subtitle!,
                      style: TextStyle(fontSize: 13, color: t.colors.hint),
                    ),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// 胶囊按钮（筛选条件 / 标签）。
class PaperPill extends StatelessWidget {
  const PaperPill({
    super.key,
    required this.label,
    this.onTap,
    this.selected = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? t.colors.accentSoft : t.colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? t.colors.accent.withValues(alpha: 0.45)
                  : t.colors.border,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: selected ? t.colors.accentStrong : t.colors.text3),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? t.colors.accentStrong : t.colors.text2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 空状态：图标 + 标题 + 说明 + 可选操作。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.hint,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String title;
  final String? hint;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: t.colors.accentSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(icon, color: t.colors.accentStrong, size: 28),
            ),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.7,
                    color: t.colors.hint,
                  ),
                ),
              ),
            if (action != null)
              Padding(padding: const EdgeInsets.only(top: 20), child: action),
          ],
        ),
      ),
    );
  }
}

/// 统计数字块。
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.label,
    this.color,
  });

  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: color ?? t.colors.text,
            height: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: t.colors.hint)),
      ],
    );
  }
}

/// 细进度条。
class PaperProgress extends StatelessWidget {
  const PaperProgress({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: 8,
        backgroundColor: t.colors.progress,
        valueColor: AlwaysStoppedAnimation(t.colors.accent),
      ),
    );
  }
}

/// 胶囊状态徽标。
class PaperBadge extends StatelessWidget {
  const PaperBadge({super.key, required this.label, this.kind = BadgeKind.neutral});

  final String label;
  final BadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    final Color bg;
    final Color fg;
    switch (kind) {
      case BadgeKind.accent:
        bg = t.colors.accentSoft;
        fg = t.colors.accentStrong;
      case BadgeKind.ok:
        bg = t.colors.success.withValues(alpha: 0.12);
        fg = t.colors.success;
      case BadgeKind.warn:
        bg = t.colors.warning.withValues(alpha: 0.12);
        fg = t.colors.warning;
      case BadgeKind.danger:
        bg = t.colors.danger.withValues(alpha: 0.12);
        fg = t.colors.danger;
      case BadgeKind.neutral:
        bg = t.colors.surface2;
        fg = t.colors.text2;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

enum BadgeKind { neutral, accent, ok, warn, danger }

/// 带背景的页面内容容器（统一左右 20 边距）。
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: padding ?? const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: children,
    );
  }
}

/// 表单字段外壳：标签 + 内容。
class FormFieldBox extends StatelessWidget {
  const FormFieldBox({super.key, required this.label, required this.child, this.hint});

  final String label;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final t = PaperTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: t.colors.hint, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          child,
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(hint!, style: TextStyle(fontSize: 11, color: t.colors.hint)),
            ),
        ],
      ),
    );
  }
}

/// 金额展示文本（等宽数字）。
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.text, {
    super.key,
    this.size = 14,
    this.color,
    this.weight = FontWeight.w700,
  });

  final String text;
  final double size;
  final Color? color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color ?? PaperTheme.of(context).colors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
