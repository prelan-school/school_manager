import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../core/ui/app_icons.dart';

/// App-wide Light / Dark mode state matching the Web portal theme toggle.
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

@immutable
class ScholaPalette extends ThemeExtension<ScholaPalette> {
  const ScholaPalette({
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.surfaceSubtle,
    required this.border,
    required this.inputBorder,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.primaryHover,
    required this.primarySoftBg,
    required this.primarySoftBorder,
    required this.indigo,
    required this.indigoSoftBg,
    required this.indigoSoftBorder,
    required this.success,
    required this.successSoftBg,
    required this.successBorder,
    required this.warning,
    required this.warningSoftBg,
    required this.warningBorder,
    required this.danger,
    required this.dangerSoftBg,
    required this.dangerBorder,
    required this.heroBg,
    required this.heroBorder,
  });

  final bool isDark;
  final Color canvas;
  final Color surface;
  final Color surfaceMuted;
  final Color surfaceSubtle;
  final Color border;
  final Color inputBorder;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color primaryHover;
  final Color primarySoftBg;
  final Color primarySoftBorder;
  final Color indigo;
  final Color indigoSoftBg;
  final Color indigoSoftBorder;
  final Color success;
  final Color successSoftBg;
  final Color successBorder;
  final Color warning;
  final Color warningSoftBg;
  final Color warningBorder;
  final Color danger;
  final Color dangerSoftBg;
  final Color dangerBorder;
  final Color heroBg;
  final Color heroBorder;

  static const light = ScholaPalette(
    isDark: false,
    canvas: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFEEF2F6),
    surfaceSubtle: Color(0xFFF8FAFD),
    border: Color(0xFFE2E8F0),
    inputBorder: Color(0xFFCBD5E1),
    divider: Color(0xFFEEF2F6),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF8290A4),
    primary: Color(0xFF1D4ED8),
    primaryHover: Color(0xFF1E40AF),
    primarySoftBg: Color(0xFFEFF6FF),
    primarySoftBorder: Color(0xFFBFDBFE),
    indigo: Color(0xFF4F46E5),
    indigoSoftBg: Color(0xFFEEF2FF),
    indigoSoftBorder: Color(0xFFC7D2FE),
    success: Color(0xFF059669),
    successSoftBg: Color(0xFFECFDF5),
    successBorder: Color(0xFFA7F3D0),
    warning: Color(0xFFD97706),
    warningSoftBg: Color(0xFFFFFBEB),
    warningBorder: Color(0xFFFDE68A),
    danger: Color(0xFFDC2626),
    dangerSoftBg: Color(0xFFFEF2F2),
    dangerBorder: Color(0xFFFECACA),
    heroBg: Color(0xFFFFFFFF),
    heroBorder: Color(0xFFE2E8F0),
  );

  static const dark = ScholaPalette(
    isDark: true,
    canvas: Color(0xFF09090B),
    surface: Color(0xFF121214),
    surfaceMuted: Color(0xFF1C1C1F),
    surfaceSubtle: Color(0xFF161618),
    border: Color(0xFF26262A),
    inputBorder: Color(0xFF38383E),
    divider: Color(0xFF222226),
    textPrimary: Color(0xFFFAFAFA),
    textSecondary: Color(0xFFA1A1AA),
    textMuted: Color(0xFF71717A),
    primary: Color(0xFFFAFAFA),
    primaryHover: Color(0xFFE4E4E7),
    primarySoftBg: Color(0xFF1E1E22),
    primarySoftBorder: Color(0xFF2E2E34),
    indigo: Color(0xFFE4E4E7),
    indigoSoftBg: Color(0xFF1E1E22),
    indigoSoftBorder: Color(0xFF2E2E34),
    success: Color(0xFF34D399),
    successSoftBg: Color(0xFF13241C),
    successBorder: Color(0xFF1B432E),
    warning: Color(0xFFFBBF24),
    warningSoftBg: Color(0xFF291E0A),
    warningBorder: Color(0xFF4C3610),
    danger: Color(0xFFF87171),
    dangerSoftBg: Color(0xFF2A1414),
    dangerBorder: Color(0xFF4C1D1D),
    heroBg: Color(0xFF121214),
    heroBorder: Color(0xFF26262A),
  );

  @override
  ScholaPalette copyWith({
    bool? isDark,
    Color? canvas,
    Color? surface,
    Color? surfaceMuted,
    Color? surfaceSubtle,
    Color? border,
    Color? inputBorder,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? primary,
    Color? primaryHover,
    Color? primarySoftBg,
    Color? primarySoftBorder,
    Color? indigo,
    Color? indigoSoftBg,
    Color? indigoSoftBorder,
    Color? success,
    Color? successSoftBg,
    Color? successBorder,
    Color? warning,
    Color? warningSoftBg,
    Color? warningBorder,
    Color? danger,
    Color? dangerSoftBg,
    Color? dangerBorder,
    Color? heroBg,
    Color? heroBorder,
  }) {
    return ScholaPalette(
      isDark: isDark ?? this.isDark,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      inputBorder: inputBorder ?? this.inputBorder,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      primaryHover: primaryHover ?? this.primaryHover,
      primarySoftBg: primarySoftBg ?? this.primarySoftBg,
      primarySoftBorder: primarySoftBorder ?? this.primarySoftBorder,
      indigo: indigo ?? this.indigo,
      indigoSoftBg: indigoSoftBg ?? this.indigoSoftBg,
      indigoSoftBorder: indigoSoftBorder ?? this.indigoSoftBorder,
      success: success ?? this.success,
      successSoftBg: successSoftBg ?? this.successSoftBg,
      successBorder: successBorder ?? this.successBorder,
      warning: warning ?? this.warning,
      warningSoftBg: warningSoftBg ?? this.warningSoftBg,
      warningBorder: warningBorder ?? this.warningBorder,
      danger: danger ?? this.danger,
      dangerSoftBg: dangerSoftBg ?? this.dangerSoftBg,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      heroBg: heroBg ?? this.heroBg,
      heroBorder: heroBorder ?? this.heroBorder,
    );
  }

  @override
  ScholaPalette lerp(covariant ThemeExtension<ScholaPalette>? other, double t) {
    if (other is! ScholaPalette) return this;
    return t < 0.5 ? this : other;
  }
}

extension ScholaContextPalette on BuildContext {
  ScholaPalette get schola =>
      Theme.of(this).extension<ScholaPalette>() ?? ScholaPalette.light;
}

class ScholaTheme {
  const ScholaTheme._();

  static ThemeData light() => _build(ScholaPalette.light, Brightness.light);
  static ThemeData dark() => _build(ScholaPalette.dark, Brightness.dark);

  static ThemeData _build(ScholaPalette p, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final baseScheme = isDark
        ? const ColorScheme(
            brightness: Brightness.dark,
            primary: Color(0xFFFAFAFA),
            onPrimary: Color(0xFF09090B),
            primaryContainer: Color(0xFF1E1E22),
            onPrimaryContainer: Color(0xFFFAFAFA),
            secondary: Color(0xFFA1A1AA),
            onSecondary: Color(0xFF09090B),
            secondaryContainer: Color(0xFF1E1E22),
            onSecondaryContainer: Color(0xFFFAFAFA),
            tertiary: Color(0xFF71717A),
            onTertiary: Color(0xFFFAFAFA),
            tertiaryContainer: Color(0xFF161618),
            onTertiaryContainer: Color(0xFFFAFAFA),
            error: Color(0xFFF87171),
            onError: Color(0xFF09090B),
            errorContainer: Color(0xFF2A1414),
            onErrorContainer: Color(0xFFF87171),
            surface: Color(0xFF121214),
            onSurface: Color(0xFFFAFAFA),
            surfaceDim: Color(0xFF0E0E10),
            surfaceBright: Color(0xFF18181B),
            surfaceContainerLowest: Color(0xFF09090B),
            surfaceContainerLow: Color(0xFF121214),
            surfaceContainer: Color(0xFF161618),
            surfaceContainerHigh: Color(0xFF1C1C1F),
            surfaceContainerHighest: Color(0xFF26262A),
            onSurfaceVariant: Color(0xFFA1A1AA),
            outline: Color(0xFF26262A),
            outlineVariant: Color(0xFF1E1E22),
            shadow: Colors.black,
            scrim: Colors.black,
            inverseSurface: Color(0xFFFAFAFA),
            onInverseSurface: Color(0xFF09090B),
            inversePrimary: Color(0xFF18181B),
            surfaceTint: Colors.transparent,
          )
        : ColorScheme(
            brightness: Brightness.light,
            primary: p.primary,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFF1F3F5),
            onPrimaryContainer: const Color(0xFF09090B),
            secondary: const Color(0xFF475569),
            onSecondary: Colors.white,
            secondaryContainer: const Color(0xFFF1F5F9),
            onSecondaryContainer: const Color(0xFF0F172A),
            tertiary: const Color(0xFF64748B),
            onTertiary: Colors.white,
            tertiaryContainer: const Color(0xFFF8FAFC),
            onTertiaryContainer: const Color(0xFF0F172A),
            error: const Color(0xFFDC2626),
            onError: Colors.white,
            errorContainer: const Color(0xFFFEF2F2),
            onErrorContainer: const Color(0xFFDC2626),
            surface: const Color(0xFFFFFFFF),
            onSurface: const Color(0xFF0F172A),
            surfaceDim: const Color(0xFFF1F3F5),
            surfaceBright: const Color(0xFFFFFFFF),
            surfaceContainerLowest: const Color(0xFFFFFFFF),
            surfaceContainerLow: const Color(0xFFF8FAFC),
            surfaceContainer: const Color(0xFFF1F5F9),
            surfaceContainerHigh: const Color(0xFFE2E8F0),
            surfaceContainerHighest: const Color(0xFFCBD5E1),
            onSurfaceVariant: const Color(0xFF475569),
            outline: const Color(0xFFE2E8F0),
            outlineVariant: const Color(0xFFEEF2F6),
            shadow: const Color(0x140F172A),
            scrim: Colors.black54,
            inverseSurface: const Color(0xFF09090B),
            onInverseSurface: Colors.white,
            inversePrimary: const Color(0xFFFAFAFA),
            surfaceTint: Colors.transparent,
          );

    const fontName = 'Plus Jakarta Sans';
    final baseTextTheme =
        ThemeData(
          useMaterial3: true,
          brightness: brightness,
          fontFamily: fontName,
        ).textTheme.apply(
          fontFamily: fontName,
          bodyColor: p.textPrimary,
          displayColor: p.textPrimary,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontName,
      colorScheme: baseScheme.copyWith(
        primary: p.primary,
        surface: p.surface,
        onSurface: p.textPrimary,
        outline: p.border,
      ),
      scaffoldBackgroundColor: p.canvas,
      cardColor: p.surface,
      dividerColor: p.divider,
      textTheme: baseTextTheme,
      primaryTextTheme: baseTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.border),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.border),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontName,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: p.textPrimary,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: p.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: p.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFFFAFAFA) : p.primary,
            width: 1.5,
          ),
        ),
        labelStyle: TextStyle(fontSize: 13, color: p.textSecondary),
        hintStyle: TextStyle(fontSize: 13, color: p.textMuted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: isDark
              ? const Color(0xFFFAFAFA)
              : const Color(0xFF0F172A),
          foregroundColor: isDark
              ? const Color(0xFF09090B)
              : Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          backgroundColor: p.surface,
          side: BorderSide(color: p.border),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.divider, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceMuted,
        selectedColor: p.primarySoftBg,
        side: BorderSide(color: p.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: isDark ? Colors.black : const Color(0x1A0F172A),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: isDark ? Colors.black : const Color(0x1A0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: isDark
            ? const Color(0xFF26262A)
            : const Color(0xFFF1F3F5),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: active
                ? (isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B))
                : p.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: active
                ? (isDark ? const Color(0xFFFAFAFA) : const Color(0xFF09090B))
                : p.textSecondary,
          );
        }),
      ),
      extensions: [p],
    );
  }
}

/// Centered max-width 1440px scrollable container matching Web SandboxWorkspace.
class ScholaPageContainer extends StatelessWidget {
  const ScholaPageContainer({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < 768;
    final hPad = width >= 640 ? 24.0 : 16.0;
    final bottomPad = isMobile ? 96.0 : 32.0;

    return SingleChildScrollView(
      padding: padding ?? EdgeInsets.fromLTRB(hPad, 20, hPad, bottomPad),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Modern elevated card matching Sleto / modern SaaS cards (16px radius, subtle border, ambient shadow).
class ScholaCard extends StatelessWidget {
  const ScholaCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.radius = 16,
    this.color,
    this.borderColor,
    this.boxShadow,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final List<BoxShadow>? boxShadow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final effectiveShadow = boxShadow ??
        (p.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x060F172A),
                  blurRadius: 16,
                  offset: Offset(0, 4),
                  spreadRadius: 0,
                ),
              ]);

    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? p.border),
        boxShadow: effectiveShadow,
      ),
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(radius),
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
            ),
    );
    return card;
  }
}

/// Page-level header matching Web module headers (`text-xl font-bold` + subtitle + right actions).
class ScholaSectionHeader extends StatelessWidget {
  const ScholaSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showDivider = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: p.textPrimary,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: 13, color: p.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
            if (actions.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
          ],
        ),
        if (showDivider) ...[
          const SizedBox(height: 14),
          Divider(height: 1, color: p.border),
        ],
      ],
    );
  }
}

class ScholaSegmentOption<T> {
  const ScholaSegmentOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Crisp segmented tab bar matching Web `inline-flex rounded-lg bg-slate-100 p-1`.
class ScholaSegmentedSwitch<T> extends StatelessWidget {
  const ScholaSegmentedSwitch({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final List<ScholaSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: options.map((opt) {
          final isSelected = opt.value == selected;
          return Material(
            color: isSelected ? p.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => onChanged(opt.value),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 12,
                  vertical: compact ? 5 : 7,
                ),
                decoration: isSelected
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: p.isDark
                              ? p.inputBorder
                              : const Color(0xFFE2E8F0),
                        ),
                      )
                    : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (opt.icon != null) ...[
                      Icon(
                        opt.icon,
                        size: 14,
                        color: isSelected ? p.primary : p.textSecondary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      opt.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? p.primary : p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Modern Sleto-inspired KPI metric card with generous spacing, top capsule pill label, tabular figures, and optional accent card fill.
class ScholaKpiCard extends StatelessWidget {
  const ScholaKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    this.icon,
    this.accentColor,
    this.softBgColor,
    this.cardColor,
    this.textColor,
    this.onTap,
  });

  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final Color? accentColor;
  final Color? softBgColor;
  final Color? cardColor;
  final Color? textColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final effectiveCardColor = (p.isDark ? null : cardColor) ?? p.surface;
    final effectiveTextColor = (p.isDark ? null : textColor) ?? p.textPrimary;
    final isCustomCard = !p.isDark && cardColor != null;

    final badgeBg = isCustomCard
        ? Colors.black.withValues(alpha: 0.12)
        : (p.isDark ? const Color(0xFF1E1E22) : p.surfaceMuted);
    final badgeBorder = isCustomCard
        ? Colors.white.withValues(alpha: 0.25)
        : p.border;
    final badgeFg = isCustomCard ? effectiveTextColor : p.textSecondary;
    final subtitleFg = isCustomCard
        ? effectiveTextColor.withValues(alpha: 0.8)
        : p.textSecondary;
    final iconBg = isCustomCard
        ? badgeBg
        : (softBgColor ?? badgeBg);
    final iconFg = isCustomCard
        ? effectiveTextColor
        : (accentColor ?? effectiveTextColor);

    return ScholaCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      radius: 16,
      color: effectiveCardColor,
      borderColor: isCustomCard ? (accentColor ?? Colors.transparent) : p.border,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(9999),
                    border: Border.all(color: badgeBorder),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      color: badgeFg,
                    ),
                  ),
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: 6),
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 15, color: iconFg),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: effectiveTextColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: subtitleFg,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Rectangular 6px-radius Web badge tag (respects zero-pill clutter rules).
class ScholaBadge extends StatelessWidget {
  const ScholaBadge({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    this.borderColor,
    this.icon,
    this.appIcon,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color? borderColor;
  final IconData? icon;
  final AppIconData? appIcon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (appIcon != null) ...[
            AppIcon(appIcon!, size: 12.5, color: foreground),
            const SizedBox(width: 4),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Friendly, unintimidating empty state with icon, guidance, and optional action.
class ScholaEmptyState extends StatelessWidget {
  const ScholaEmptyState({
    super.key,
    this.icon,
    this.appIcon,
    required this.title,
    required this.message,
    this.action,
  }) : assert(
         icon != null || appIcon != null,
         'Provide either icon or appIcon.',
       );

  final IconData? icon;
  final AppIconData? appIcon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return ScholaCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      color: p.surfaceSubtle,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: p.primarySoftBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.primarySoftBorder),
                ),
                child: appIcon != null
                    ? Center(child: AppIcon(appIcon!, size: 22, color: p.primary))
                    : Icon(icon, size: 22, color: p.primary),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              if (action != null) ...[const SizedBox(height: 14), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Progressive disclosure section card so rich screens stay calm and well-broken-down.
class ScholaCollapsibleSection extends StatefulWidget {
  const ScholaCollapsibleSection({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.badgeText,
    this.initiallyExpanded = false,
    required this.child,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final String? badgeText;
  final bool initiallyExpanded;
  final Widget child;
  final Widget? trailing;

  @override
  State<ScholaCollapsibleSection> createState() =>
      _ScholaCollapsibleSectionState();
}

class _ScholaCollapsibleSectionState extends State<ScholaCollapsibleSection> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return ScholaCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(12),
              bottom: Radius.circular(_expanded ? 0 : 12),
            ),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: p.surfaceMuted,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Icon(widget.icon, size: 17, color: p.primary),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              widget.title,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            if (widget.badgeText != null &&
                                widget.badgeText!.isNotEmpty)
                              ScholaBadge(
                                label: widget.badgeText!,
                                foreground: p.textSecondary,
                                background: p.surfaceMuted,
                                borderColor: p.border,
                              ),
                          ],
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle!,
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.trailing != null) ...[
                    const SizedBox(width: 8),
                    widget.trailing!,
                  ],
                  const SizedBox(width: 8),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: p.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(height: 1, color: p.border),
                Padding(padding: const EdgeInsets.all(18), child: widget.child),
              ],
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
          ),
        ],
      ),
    );
  }
}
