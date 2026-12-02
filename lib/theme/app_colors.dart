import 'package:material_ui/material_ui.dart';

/// Central brand palette for Suman Traders.
/// Picked by eye from the design PDF.
abstract final class AppColors {
  /// New design palette
  static const Color darkGreen = Color(0xFF0F4D3A);
  static const Color darkGreenDark = Color(0xFF0B3B2C);
  static const Color gold = Color(0xFFC9A24B);
  static const Color cream = Color(0xFFF5F2E8);
  static const Color beigeBorder = Color(0xFFD9CFB0);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color textOnDark = Color(0xFFFFFFFF);
  static const Color textOnCream = Color(0xFF2B2326);

  /// Auth form palette — fixed (never theme-dependent) so fields stay readable
  /// on the cream background in both system light and dark mode.
  static const Color authLabel = Color(0xFF6B6B5E);
  static const Color authInputText = Color(0xFF1F1F1A);
  static const Color authHint = Color(0xFF9A9A8C);
  static const Color authError = Color(0xFFB3261E);
  static const Color authToggleBg = Color(0xFFEFE6CF);
  static const Color authSuffix = Color(0xFF5A5A4E);

  /// Legacy palette (kept so the existing theme code keeps working)
  static const Color seed = Color(0xFF8E2A3C);
  static const Color ink = Color(0xFF2B2326);
  static const Color card = Color(0xFFFFFFFF);
  static const Color muted = Color(0xFF7A6A6E);
  static const Color darkSurface = Color(0xFF1C1719);
  static const Color darkMuted = Color(0xFFC9B7BC);
  static const Color darkOutline = Color(0xFF4A3D41);
  static const Color inStock = Color(0xFF2E7D5B);
  static const Color lowStock = Color(0xFFE0A100);
  static const Color outOfStock = Color(0xFFC0392B);
}
