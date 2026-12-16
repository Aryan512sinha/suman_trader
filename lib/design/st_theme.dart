import 'package:material_ui/material_ui.dart';

import '../theme/shared_axis_page_transitions.dart';
import 'st_tokens.dart';

abstract final class STTheme {
  static ThemeData get light {
    const scheme = ColorScheme.light(
      primary: STTokens.primary,
      onPrimary: STTokens.onPrimary,
      secondary: STTokens.accent,
      onSecondary: STTokens.ink,
      error: STTokens.danger,
      onError: STTokens.surface,
      surface: STTokens.surface,
      onSurface: STTokens.ink,
      surfaceTint: STTokens.transparent,
      primaryContainer: STTokens.primaryTint,
      onPrimaryContainer: STTokens.primaryDark,
      secondaryContainer: STTokens.sand,
      onSecondaryContainer: STTokens.ink,
      errorContainer: STTokens.dangerTint,
      onErrorContainer: STTokens.danger,
      tertiary: STTokens.primaryMid,
      onTertiary: STTokens.surface,
      tertiaryContainer: STTokens.primarySoft,
      onTertiaryContainer: STTokens.primaryDark,
      outline: STTokens.line,
      outlineVariant: STTokens.line,
      onSurfaceVariant: STTokens.inkSoft,
      shadow: STTokens.primaryDeep,
      scrim: STTokens.scrim,
      inverseSurface: STTokens.primaryDark,
      onInverseSurface: STTokens.surface,
      inversePrimary: STTokens.primaryTint,
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(STTokens.radiusMd),
      borderSide: const BorderSide(
        color: STTokens.line,
        width: STTokens.borderWidth,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: PageTransitionsTheme(builders: {
        ...const PageTransitionsTheme().builders,
        TargetPlatform.android: const SharedAxisPageTransitionsBuilder(),
      }),
      colorScheme: scheme,
      fontFamily: STTokens.bodyFont,
      scaffoldBackgroundColor: STTokens.background,
      canvasColor: STTokens.surface,
      cardColor: STTokens.surface,
      appBarTheme: const AppBarTheme(
        backgroundColor: STTokens.surface,
        foregroundColor: STTokens.ink,
        surfaceTintColor: STTokens.transparent,
      ),
      cardTheme: const CardThemeData(
        color: STTokens.surface,
        surfaceTintColor: STTokens.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: STTokens.surface,
        hintStyle: const TextStyle(color: STTokens.inkSoft),
        enabledBorder: border,
        border: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(
            color: STTokens.accent,
            width: STTokens.focusBorderWidth,
          ),
        ),
        errorBorder: border.copyWith(
          borderSide: const BorderSide(color: STTokens.danger),
        ),
        focusedErrorBorder: border.copyWith(
          borderSide: const BorderSide(
            color: STTokens.danger,
            width: STTokens.focusBorderWidth,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: STTokens.space16,
          vertical: STTokens.space12,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: STTokens.primary,
          foregroundColor: STTokens.surface,
          minimumSize: const Size.fromHeight(STTokens.filledButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(STTokens.radiusMd),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: STTokens.primary,
        foregroundColor: STTokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(STTokens.radiusLg),
        ),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: STTokens.sand,
        selectedColor: STTokens.primaryTint,
        side: BorderSide(
          color: STTokens.line,
          width: STTokens.borderWidth,
        ),
        shape: StadiumBorder(),
        labelStyle: TextStyle(color: STTokens.ink),
        padding: EdgeInsets.symmetric(
          horizontal: STTokens.space12,
          vertical: STTokens.space8,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: STTokens.primaryDark,
        contentTextStyle: const TextStyle(
          color: STTokens.surface,
          fontFamily: STTokens.bodyFont,
        ),
        actionTextColor: STTokens.accentOnDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(STTokens.radiusMd),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: STTokens.surface,
        surfaceTintColor: STTokens.transparent,
        showDragHandle: true,
        dragHandleColor: STTokens.line,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(STTokens.radiusXl),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: STTokens.surface,
        surfaceTintColor: STTokens.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(STTokens.radiusMd),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: STTokens.surface,
        surfaceTintColor: STTokens.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(STTokens.radiusMd),
        ),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: STTokens.surface,
        selectedItemColor: STTokens.primary,
        unselectedItemColor: STTokens.inkSoft,
        elevation: STTokens.noElevation,
      ),
      dividerTheme: const DividerThemeData(
        color: STTokens.line,
        thickness: STTokens.dividerThickness,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: STTokens.primary,
      ),
    );
  }
}
