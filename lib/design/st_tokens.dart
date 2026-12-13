import 'package:material_ui/material_ui.dart';

/// All app colors live here so the full palette can be changed in one place.
abstract final class STTokens {
  static const Color primary = Color(0xFF203B55);
  static const Color onPrimary = surface;
  static const Color primaryDark = Color(0xFF182F45);
  static const Color primaryDeep = Color(0xFF122438);
  static const Color primaryMid = Color(0xFF365A78);
  static const Color tint = Color(0xFFDCE7F1);
  static const Color primaryTint = tint;
  static const Color primarySoft = Color(0xFFEDF3F8);

  static const Color accent = Color(0xFFA97D36);
  static const Color accentOnDark = Color(0xFFF2D699);
  static const Color accentText = Color(0xFF76521E);

  static const Color background = Color(0xFFF4F6F8);
  static const Color bg = background;
  static const Color surface = Color(0xFFFFFFFF);
  static const Color sand = Color(0xFFE9EEF3);
  static const Color line = Color(0xFFD7E0E8);

  static const Color ink = Color(0xFF192C3D);
  static const Color inkSoft = Color(0xFF4C5F70);
  static const Color inkFaint = Color(0xFF607385);

  static const Color success = Color(0xFF25694A);
  static const Color successTint = Color(0xFFE2F0E7);
  static const Color warning = Color(0xFF7A5400);
  static const Color warningTint = Color(0xFFFBEFCF);
  static const Color danger = Color(0xFFB3261E);
  static const Color dangerTint = Color(0xFFF8E0DD);

  static const Color photoBackdrop = Colors.black;
  static const Color transparent = Color(0x00000000);
  static const Color scrim = Color(0x52000000);
  static const Color softShadow = Color(0x14122438);
  static const Color liftShadow = Color(0x24122438);
  static const Color actionSurface = Color(0x24FFFFFF);

  static AnimationStyle sheetMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 220),
              reverseDuration: Duration(milliseconds: 180),
            );

  static const double radiusSm = 12;
  static const double radiusMd = 14;
  static const double radiusLg = 20;
  static const double radiusXl = 28;
  static const double radiusQty = 10;
  static const double radiusPill = 999;

  static const double zero = 0;
  static const double noElevation = 0;
  static const double borderWidth = 1;
  static const double focusBorderWidth = 1.8;
  static const double dividerThickness = 1;
  static const double strokeCenterInset = 0.5;
  static const double filledButtonHeight = 52;
  static const double buttonMinWidth = 64;
  static const double textButtonHeight = 48;
  static const double headerEyebrowLetterSpacing = 2.2;
  static const double sectionLabelLetterSpacing = 1.6;
  static const double navIndicatorWidthFraction = 0.64;
  static const double summaryStatGap = 10;
  static const double searchToFiltersGap = 14;
  static const double filterRowsGap = 6;
  static const double stockGridMaxWidth = 230;

  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;

  static const double headerActionSize = 44;
  static const double headerEyebrowSize = 11;
  static const double headerTitleSize = 26;
  static const double sectionLabelSize = 11.5;
  static const double statIconSize = 28;
  static const double statValueSize = 19;
  static const double statLabelSize = 11;
  static const double searchFieldHeight = 48;
  static const double chipHeight = 40;
  static const double badgeTextSize = 11;
  static const double stockPhotoSize = 72;
  static const double stockTitleSize = 16;
  static const double stockSubtitleSize = 12.5;
  static const double sellButtonHeight = 44;
  static const double bottomNavHeight = 72;
  static const double bottomNavLabelSize = 11;
  static const double navIndicatorHeight = 3;
  static const double dashedBorderWidth = 1.5;
  static const double dashLength = 6;
  static const double dashGap = 4;
  static const double stepperButtonSize = 44;
  static const double chipDotSize = 10;
  static const double stockDotSize = 8;

  static const String headingFont = 'Playfair Display';
  static const numberFeatures = [FontFeature.tabularFigures()];
  static const String bodyFont = 'Poppins';
  static const String amountFont = 'Playfair Display';
  static const FontWeight regularWeight = FontWeight.w500;
  static const FontWeight mediumWeight = FontWeight.w600;
  static const FontWeight boldWeight = FontWeight.w700;

  static const List<BoxShadow> soft = [
    BoxShadow(
      color: softShadow,
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
  ];

  static const List<BoxShadow> lift = [
    BoxShadow(
      color: liftShadow,
      blurRadius: 28,
      offset: Offset(0, 12),
    ),
  ];

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryDark, primary],
  );
}
