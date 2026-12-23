import 'package:material_ui/material_ui.dart';

/// Semantic design tokens exposed through the [Theme]. Screens read colors
/// from here instead of hardcoding values, so light and dark themes stay in
/// sync and the palette can evolve in one place.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.success,
    required this.danger,
    required this.warning,
    required this.info,
    required this.purple,
    required this.cardShadow,
  });

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color success;
  final Color danger;
  final Color warning;
  final Color info;
  final Color purple;
  final List<BoxShadow> cardShadow;

  LinearGradient get primaryGradient => LinearGradient(
    colors: [primary, Color.lerp(primary, info, 0.35)!],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Light palette from the pharmacy design specification.
  static const light = AppTokens(
    background: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF2F4F7),
    border: Color(0xFFE8EBEF),
    textPrimary: Color(0xFF202A35),
    textSecondary: Color(0xFF77818D),
    textMuted: Color(0xFF9AA3AD),
    primary: Color(0xFF15966A),
    success: Color(0xFF22A06B),
    danger: Color(0xFFDC5555),
    warning: Color(0xFFE9A23B),
    info: Color(0xFF4DA3FF),
    purple: Color(0xFF7B5CFA),
    cardShadow: [
      BoxShadow(color: Color(0x0D1B2733), blurRadius: 18, offset: Offset(0, 6)),
    ],
  );

  /// Dark palette: near-black background with elevated charcoal surfaces.
  static const dark = AppTokens(
    background: Color(0xFF0A0A0C),
    surface: Color(0xFF141418),
    surfaceAlt: Color(0xFF1C1C22),
    border: Color(0xFF2A2A32),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFF9A9AA6),
    textMuted: Color(0xFF6B6B78),
    primary: Color(0xFF2BC48F),
    success: Color(0xFF4ADE80),
    danger: Color(0xFFFF5A5A),
    warning: Color(0xFFFFB020),
    info: Color(0xFF4DA3FF),
    purple: Color(0xFF7B5CFA),
    cardShadow: [
      BoxShadow(color: Color(0x40000000), blurRadius: 20, offset: Offset(0, 8)),
    ],
  );

  @override
  AppTokens copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? primary,
    Color? success,
    Color? danger,
    Color? warning,
    Color? info,
    Color? purple,
    List<BoxShadow>? cardShadow,
  }) {
    return AppTokens(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      purple: purple ?? this.purple,
      cardShadow: cardShadow ?? this.cardShadow,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      purple: Color.lerp(purple, other.purple, t)!,
      cardShadow: t < 0.5 ? cardShadow : other.cardShadow,
    );
  }
}

extension AppTokensContext on BuildContext {
  /// Current palette (light or dark) from the active theme.
  AppTokens get tokens =>
      Theme.of(this).extension<AppTokens>() ?? AppTokens.light;
}
