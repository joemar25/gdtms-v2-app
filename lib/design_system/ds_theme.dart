// DOCS: docs/development-standards.md
import 'package:flutter/material.dart';
import 'tokens/ds_colors.dart';
import 'tokens/ds_typography.dart';
import 'tokens/ds_spacing.dart';
import 'tokens/ds_styles.dart';

/// DSTheme - Centralized theme configuration for the FSI Design System.
/// This separates the theme building logic (Component Configs) from the raw tokens (DSColors).
class DSTheme {
  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;

    final scaffoldColor = isDark
        ? DSColors.scaffoldDark
        : DSColors.scaffoldLight;
    final cardColor = isDark ? DSColors.cardDark : DSColors.cardLight;
    final primaryLabel = isDark
        ? DSColors.labelPrimaryDark
        : DSColors.labelPrimary;
    final secondaryLabel = isDark
        ? DSColors.labelSecondaryDark
        : DSColors.labelSecondary;
    final activePrimary = isDark ? DSColors.primaryDark : DSColors.primary;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      primaryColor: activePrimary,
      scaffoldBackgroundColor: scaffoldColor,
      dividerColor: isDark ? DSColors.separatorDark : DSColors.separatorLight,

      colorScheme: ColorScheme.fromSeed(
        seedColor: DSColors.primary,
        brightness: brightness,
        primary: activePrimary,
        onPrimary: DSColors.white,
        secondary: DSColors.accent,
        onSecondary: DSColors.white,
        error: DSColors.error,
        onError: DSColors.white,
        surface: cardColor,
        onSurface: primaryLabel,
        outline: isDark ? DSColors.separatorDark : DSColors.separatorLight,
      ),

      // App Bar Theme — transparent so [DSGlassChrome] / BackdropFilter can frost
      // content & shell scenery behind header. Opaque card here kills glass.
      appBarTheme: AppBarTheme(
        backgroundColor: DSColors.transparent,
        surfaceTintColor: DSColors.transparent,
        elevation: DSStyles.elevationNone,
        scrolledUnderElevation: DSStyles.elevationNone,
        centerTitle: false,
        iconTheme: IconThemeData(color: primaryLabel),
        titleTextStyle: DSTypography.subTitle(
          color: primaryLabel,
        ).copyWith(fontSize: DSTypography.sizeLg),
      ),

      // Bottom nav slot Material — must stay transparent for floating glass bar.
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: DSColors.transparent,
        elevation: DSStyles.elevationNone,
      ),

      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (BuildContext context) =>
            const Icon(Icons.arrow_back_ios_new_rounded),
      ),

      textTheme: TextTheme(
        // Display Styles (Hero/Large Text)
        displayLarge: DSTypography.display(color: primaryLabel),
        displayMedium: DSTypography.heading(color: primaryLabel),
        displaySmall: DSTypography.title(color: primaryLabel),

        // Heading Styles
        headlineLarge: DSTypography.heading(color: primaryLabel),
        headlineMedium: DSTypography.heading(
          color: primaryLabel,
          fontSize: DSTypography.sizeLg,
        ),
        headlineSmall: DSTypography.title(color: primaryLabel),

        // Title Styles
        titleLarge: DSTypography.title(color: primaryLabel),
        titleMedium: DSTypography.subTitle(color: primaryLabel),
        titleSmall: DSTypography.subTitle(
          color: primaryLabel,
          fontSize: DSTypography.sizeSm,
          fontWeight: FontWeight.w700,
        ),

        // Body Styles
        bodyLarge: DSTypography.body(
          color: primaryLabel,
          fontWeight: FontWeight.w800,
        ),
        bodyMedium: DSTypography.body(color: primaryLabel),
        bodySmall: DSTypography.caption(color: secondaryLabel),

        // Label Styles
        labelLarge: DSTypography.button(color: primaryLabel),
        labelMedium: DSTypography.label(color: primaryLabel),
        labelSmall: DSTypography.label(
          color: secondaryLabel,
          fontSize: DSTypography.sizeXs,
        ),
      ),

      // Card Theme
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: DSStyles.elevationNone,
        margin: EdgeInsets.symmetric(
          horizontal: DSSpacing.md,
          vertical: DSSpacing.sm,
        ),
        shape: RoundedRectangleBorder(borderRadius: DSStyles.cardRadius),
      ),

      // Elevated Buttons — 48px min height per spec
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: activePrimary,
          foregroundColor: DSColors.white,
          disabledBackgroundColor: activePrimary.withValues(alpha: 0.35),
          disabledForegroundColor: DSColors.white.withValues(alpha: 0.85),
          elevation: DSStyles.elevationNone,
          minimumSize: const Size.fromHeight(48),
          padding: EdgeInsets.symmetric(
            vertical: DSSpacing.md,
            horizontal: DSSpacing.xl,
          ),
          textStyle: DSTypography.button(),
          shape: RoundedRectangleBorder(borderRadius: DSStyles.cardRadius),
        ),
      ),

      // Filled Buttons — same disabled language (avoid black-on-black docks)
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: activePrimary,
          foregroundColor: DSColors.white,
          disabledBackgroundColor: activePrimary.withValues(alpha: 0.35),
          disabledForegroundColor: DSColors.white.withValues(alpha: 0.85),
          elevation: DSStyles.elevationNone,
          minimumSize: const Size.fromHeight(48),
          padding: EdgeInsets.symmetric(
            vertical: DSSpacing.md,
            horizontal: DSSpacing.xl,
          ),
          textStyle: DSTypography.button(),
          shape: RoundedRectangleBorder(borderRadius: DSStyles.cardRadius),
        ),
      ),

      // Outlined Buttons — same radius as filled/elevated (no M3 stadium pill)
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: activePrimary,
          minimumSize: const Size.fromHeight(48),
          padding: EdgeInsets.symmetric(
            vertical: DSSpacing.md,
            horizontal: DSSpacing.xl,
          ),
          textStyle: DSTypography.button(),
          side: BorderSide(
            color: isDark ? DSColors.separatorDark : DSColors.separatorLight,
          ),
          shape: RoundedRectangleBorder(borderRadius: DSStyles.cardRadius),
        ),
      ),

      // Text Buttons
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: activePrimary,
          textStyle: DSTypography.button(
            color: activePrimary,
          ).copyWith(fontSize: DSTypography.sizeMd),
        ),
      ),

      // Input Decoration
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? DSColors.secondarySurfaceDark
            : DSColors.secondarySurfaceLight,
        contentPadding: EdgeInsets.symmetric(
          horizontal: DSSpacing.lg,
          vertical: DSSpacing.md,
        ),
        border: OutlineInputBorder(
          borderRadius: DSStyles.cardRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: DSStyles.cardRadius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: DSStyles.cardRadius,
          borderSide: BorderSide(
            color: activePrimary,
            width: DSStyles.borderWidth * 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: DSStyles.cardRadius,
          borderSide: const BorderSide(color: DSColors.error, width: 1),
        ),
        labelStyle: DSTypography.caption(color: secondaryLabel),
      ),

      // Dialog Theme
      dialogTheme: DialogThemeData(
        backgroundColor: cardColor,
        elevation: DSStyles.elevationNone,
        shape: RoundedRectangleBorder(borderRadius: DSStyles.cardRadius),
        titleTextStyle: DSTypography.heading(
          color: primaryLabel,
        ).copyWith(fontSize: DSTypography.sizeLg),
        contentTextStyle: DSTypography.body(color: secondaryLabel),
      ),

      // Bottom Sheet Theme
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: DSColors.transparent,
        elevation: DSStyles.elevationNone,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(DSStyles.radiusSheet),
          ),
        ),
      ),

      // Divider Theme
      dividerTheme: DividerThemeData(
        color: isDark ? DSColors.separatorDark : DSColors.separatorLight,
        thickness: 1,
        space: 1,
      ),

      // List Tile Theme
      listTileTheme: ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: DSSpacing.md),
        titleTextStyle: DSTypography.body(
          color: primaryLabel,
        ).copyWith(fontWeight: FontWeight.w700),
        subtitleTextStyle: DSTypography.caption(color: secondaryLabel),
        iconColor: secondaryLabel,
      ),

      // SnackBar Theme
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? DSColors.cardElevatedDark : DSColors.white,
        contentTextStyle: DSTypography.body(
          color: isDark ? DSColors.labelPrimaryDark : DSColors.labelPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: DSStyles.pillRadius),
        elevation: 4,
      ),

      // TabBar Theme
      tabBarTheme: TabBarThemeData(
        labelColor: activePrimary,
        unselectedLabelColor: secondaryLabel,
        labelStyle: DSTypography.button(),
        unselectedLabelStyle: DSTypography.button(),
        indicatorSize: TabBarIndicatorSize.label,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(
            color: activePrimary,
            width: DSStyles.strokeWidth,
          ),
        ),
      ),

      // Checkbox / Radio / Switch
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return activePrimary;
          return null;
        }),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DSStyles.radiusXS),
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return activePrimary;
          return null;
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return DSColors.white;
          if (isDark) return DSColors.labelTertiaryDark;
          return DSColors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return activePrimary;
          if (isDark) return DSColors.white.withValues(alpha: 0.1);
          return DSColors.separatorLight;
        }),
        trackOutlineColor: WidgetStateProperty.all(DSColors.transparent),
      ),
    );
  }
}
