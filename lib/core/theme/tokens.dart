import 'package:material_ui/material_ui.dart';

/// 设计令牌：暖玫主题（Warm Rose Blush）——温暖亲切的玫粉/奶油色系；
/// 与旧版/复习 App 的米橙纸感主题明确区分，保留同一套语义色名与对比度结构。
@immutable
class PaperColors {
  const PaperColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.rail,
    required this.text,
    required this.text2,
    required this.text3,
    required this.hint,
    required this.border,
    required this.borderStrong,
    required this.accent,
    required this.accentStrong,
    required this.accentSoft,
    required this.accent2,
    required this.success,
    required this.warning,
    required this.danger,
    required this.progress,
    required this.onAccent,
    required this.cardLine,
    required this.glass,
    required this.glassBorder,
    required this.accentGradientStart,
    required this.accentGradientEnd,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color rail;
  final Color text;
  final Color text2;
  final Color text3;
  final Color hint;
  final Color border;
  final Color borderStrong;
  final Color accent;
  final Color accentStrong;
  final Color accentSoft;
  final Color accent2;
  final Color success;
  final Color warning;
  final Color danger;
  final Color progress;
  final Color onAccent;
  final Color cardLine;
  final Color glass;
  final Color glassBorder;
  final Color accentGradientStart;
  final Color accentGradientEnd;
}

const paperLight = PaperColors(
  bg: Color(0xFFF8EEE9), // 暖奶油粉底
  surface: Color(0xFFFFFBF8),
  surface2: Color(0xFFF6E9E3),
  surface3: Color(0xFFEBDAD3),
  rail: Color(0xFFF2E3DC),
  text: Color(0xFF3D2C2B), // 暖可可棕文字
  text2: Color(0xFF6B5553),
  text3: Color(0xFF8D7673),
  hint: Color(0xFF9C8582),
  border: Color(0xFFF2E3DD),
  borderStrong: Color(0xFFE2CEC8),
  accent: Color(0xFFBC5469), // 干枯暖玫（白字对比 ≥ 4.5）
  accentStrong: Color(0xFF8E3548),
  accentSoft: Color(0xFFFCE9EB),
  accent2: Color(0xFFE9A5A0), // 蜜桃粉
  success: Color(0xFF4E8A6B),
  warning: Color(0xFFA56B22),
  danger: Color(0xFFB24850),
  progress: Color(0x2EBC5469),
  onAccent: Color(0xFFFFFFFF),
  cardLine: Color(0x0B000000),
  glass: Color(0xA8FFFBF8),
  glassBorder: Color(0xCCFFFFFF),
  accentGradientStart: Color(0xFFE1939C),
  accentGradientEnd: Color(0xFFBC5469),
);

const paperDark = PaperColors(
  bg: Color(0xFF1C1618), // 暖深李棕
  surface: Color(0xFF272022),
  surface2: Color(0xFF2F2729),
  surface3: Color(0xFF3A3033),
  rail: Color(0xFF171214),
  text: Color(0xFFF3E7E4),
  text2: Color(0xFFD6C4C1),
  text3: Color(0xFFA99290),
  hint: Color(0xFFA99290),
  border: Color(0xFF3C3134),
  borderStrong: Color(0xFF524449),
  accent: Color(0xFFE58A9C),
  accentStrong: Color(0xFFF6BCC5),
  accentSoft: Color(0xFF3D272D),
  accent2: Color(0xFFD98A86),
  success: Color(0xFF6DB58F),
  warning: Color(0xFFE0AC6A),
  danger: Color(0xFFF08A90),
  progress: Color(0xFF3B2D32),
  onAccent: Color(0xFF241417),
  cardLine: Color(0xFF3C3134),
  glass: Color(0x9E282022),
  glassBorder: Color(0x14FFFFFF),
  accentGradientStart: Color(0xFFD98A86),
  accentGradientEnd: Color(0xFFB9556B),
);

const paperRadii = PaperRadii(sm: 10, md: 14, lg: 20, xl: 28);

@immutable
class PaperRadii {
  const PaperRadii({
    required this.sm,
    required this.md,
    required this.lg,
    required this.xl,
  });

  final double sm;
  final double md;
  final double lg;
  final double xl;
}

@immutable
class PaperTheme extends ThemeExtension<PaperTheme> {
  const PaperTheme({required this.colors, required this.radii});

  final PaperColors colors;
  final PaperRadii radii;

  LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors.accentGradientStart, colors.accentGradientEnd],
      );

  List<BoxShadow> get shadow1 => const [
        BoxShadow(color: Color(0x0A000000), blurRadius: 30, offset: Offset(0, 8)),
        BoxShadow(color: Color(0x05000000), blurRadius: 2, offset: Offset(0, 1)),
      ];

  List<BoxShadow> get shadow2 => const [
        BoxShadow(color: Color(0x12000000), blurRadius: 40, offset: Offset(0, 12)),
        BoxShadow(color: Color(0x08000000), blurRadius: 6, offset: Offset(0, 2)),
      ];

  @override
  PaperTheme copyWith({PaperColors? colors, PaperRadii? radii}) =>
      PaperTheme(colors: colors ?? this.colors, radii: radii ?? this.radii);

  @override
  PaperTheme lerp(ThemeExtension<PaperTheme>? other, double t) {
    if (other is! PaperTheme) return this;
    return PaperTheme(
      colors: t < 0.5 ? colors : other.colors,
      radii: t < 0.5 ? radii : other.radii,
    );
  }

  static PaperTheme of(BuildContext context) =>
      Theme.of(context).extension<PaperTheme>()!;
}

ThemeData buildPaperTheme({
  required PaperColors c,
  required Brightness brightness,
}) {
  final isDark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.accentStrong,
    secondary: c.accent2,
    onSecondary: c.onAccent,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.accentStrong,
    tertiary: c.success,
    onTertiary: isDark ? c.onAccent : Colors.white,
    error: c.danger,
    onError: Colors.white,
    surface: c.bg,
    onSurface: c.text,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface2,
    surfaceContainer: c.surface2,
    surfaceContainerHigh: c.surface3,
    surfaceContainerHighest: c.surface3,
    onSurfaceVariant: c.text2,
    outline: c.borderStrong,
    outlineVariant: c.border,
    shadow: const Color(0xFF000000),
    scrim: const Color(0x66000000),
    inverseSurface: c.text,
    onInverseSurface: c.bg,
    inversePrimary: c.accentStrong,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
  );

  final textTheme = base.textTheme.apply(
    bodyColor: c.text,
    displayColor: c.text,
  );

  return base.copyWith(
    extensions: [PaperTheme(colors: c, radii: paperRadii)],
    textTheme: textTheme.copyWith(
      displaySmall: textTheme.displaySmall?.copyWith(
        fontSize: 40,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
      headlineMedium: textTheme.headlineMedium?.copyWith(
        fontSize: 32,
        height: 1.25,
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: textTheme.headlineSmall?.copyWith(
        fontSize: 24,
        height: 1.3,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: textTheme.titleLarge?.copyWith(
        fontSize: 20,
        height: 1.4,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: textTheme.titleMedium?.copyWith(
        fontSize: 16,
        height: 1.5,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: textTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.7),
      bodyMedium: textTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.7),
      bodySmall: textTheme.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.6,
        color: c.hint,
      ),
      labelLarge: textTheme.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(paperRadii.lg),
        side: BorderSide(color: c.cardLine),
      ),
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.text,
      elevation: 0,
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(paperRadii.xl),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(paperRadii.md),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(paperRadii.md),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(paperRadii.md),
        borderSide: BorderSide(color: c.accent.withValues(alpha: 0.55)),
      ),
      hintStyle: TextStyle(color: c.hint),
      labelStyle: TextStyle(color: c.hint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text,
      contentTextStyle: TextStyle(color: c.surface),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(paperRadii.md),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(paperRadii.md),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text2,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(paperRadii.md),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accentStrong,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      shape: const CircleBorder(),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.glass,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.accentSoft,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 10,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? c.accentStrong : c.text3,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 22,
          color: selected ? c.accentStrong : c.text3,
        );
      }),
    ),
  );
}
