import '../design/st_tokens.dart';

import 'package:material_ui/material_ui.dart';

/// Central brand palette for Suman Traders.
/// Picked by eye from the design PDF.
abstract final class AppColors {
  /// New design palette
  static const Color darkGreen = STTokens.primary;
  static const Color darkGreenDark = STTokens.primaryDark;
  static const Color gold = STTokens.accent;
  static const Color cream = STTokens.bg;
  static const Color beigeBorder = STTokens.line;
  static const Color surfaceWhite = STTokens.surface;
  static const Color textOnDark = STTokens.surface;
  static const Color textOnCream = STTokens.ink;

  /// Auth form palette — fixed (never theme-dependent) so fields stay readable
  /// on the cream background in both system light and dark mode.
  static const Color authLabel = STTokens.inkSoft;
  static const Color authInputText = STTokens.ink;
  static const Color authHint = STTokens.inkFaint;
  static const Color authError = STTokens.danger;
  static const Color authToggleBg = STTokens.sand;
  static const Color authSuffix = STTokens.inkSoft;

  /// Legacy palette (kept so the existing theme code keeps working)
  static const Color seed = darkGreen;
  static const Color ink = STTokens.ink;
  static const Color card = STTokens.surface;
  static const Color muted = STTokens.inkSoft;
  static const Color darkSurface = STTokens.primaryDeep;
  static const Color darkMuted = STTokens.inkSoft;
  static const Color darkOutline = STTokens.line;
  static const Color inStock = STTokens.success;
  static const Color lowStock = STTokens.warning;
  static const Color outOfStock = STTokens.danger;
}
