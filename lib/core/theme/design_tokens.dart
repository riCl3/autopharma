import 'package:material_ui/material_ui.dart';

/// Central design tokens from the Pharmacy Management UI specification.
class DesignTokens {
  DesignTokens._();

  static const Color background = Color(0xFFF7F8FA);
  static const Color primary = Color(0xFF15966A);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color primaryText = Color(0xFF202A35);
  static const Color secondaryText = Color(0xFF77818D);
  static const Color border = Color(0xFFE8EBEF);
  static const Color danger = Color(0xFFDC5555);
  static const Color warning = Color(0xFFE9A23B);

  /// Inter is registered in pubspec; this keeps the font family in one place.
  static const String fontFamily = 'Inter';
}
