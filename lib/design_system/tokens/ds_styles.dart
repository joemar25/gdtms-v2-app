// DOCS: docs/development-standards.md
import 'package:flutter/material.dart';
import 'package:fsi_courier_app/design_system/tokens/ds_colors.dart';

/// Design-system shape and opacity tokens.
///
/// STABILITY RULE: Only 3 to 5 standard tiers allowed per category.
/// REJECT any new tier requests that exceed this scale.
class DSStyles {
  // ── Border Radii ──────────────────────────────────────────────────────────
  static const double radiusXS = 4.0; // micro elements
  static const double radiusSM = 6.0; // tight elements
  static const double radiusMD = 8.0; // default inputs, buttons
  static const double radiusLG = 10.0; // cards, standard
  static const double radiusXL = 14.0; // larger cards
  static const double radius2XL = 18.0; // modals, bottom sheets
  static const double radius3XL = 22.0; // hero elements

  static const double radiusSheet = radius2XL;
  static final BorderRadius sheetRadius = BorderRadius.circular(radiusSheet);

  static const double radiusCard = radiusLG;
  static final BorderRadius cardRadius = BorderRadius.circular(radiusCard);

  static const double radiusPill = radiusMD;
  static final BorderRadius pillRadius = BorderRadius.circular(radiusPill);

  static const double radiusBadge = radiusLG;
  static final BorderRadius badgeRadius = BorderRadius.circular(radiusBadge);

  static const double radiusCircular = radius3XL;
  static final BorderRadius circularRadius = BorderRadius.circular(
    radiusCircular,
  );

  static const double radiusFull = 9999.0;
  static final BorderRadius fullRadius = BorderRadius.circular(radiusFull);

  static const double shadowBlurHero = 40.0;
  static const Offset shadowOffsetHero = Offset(0, 16);

  // ── Opacities / Alpha ─────────────────────────────────────────────────────
  static const double alphaSoft = 0.05;
  static const double alphaSubtle = 0.12;
  static const double alphaMuted = 0.25;
  static const double alphaDisabled = 0.54;
  static const double alphaOpaque = 0.90;
  static const double alphaTransparent = 0.0;

  // ── Borders & Strokes ─────────────────────────────────────────────────────
  static const double borderWidth = 1.0;
  static const double strokeWidth = 2.0;

  // ── Text Heights ──────────────────────────────────────────────────────────
  static const double heightTight = 1.1;
  static const double heightNormal = 1.4;
  static const double heightRelaxed = 1.6;

  // ── Elevations ────────────────────────────────────────────────────────────
  static const double elevationNone = 0.0;
  static const double elevationXS = 2.0;
  static const double elevationSM = 4.0;
  static const double elevationMD = 8.0;
  static const double elevationLG = 12.0;

  // ── Shadows ───────────────────────────────────────────────────────────────
  static List<BoxShadow> shadowXS(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: (isDark ? DSColors.black : DSColors.primary).withValues(
          alpha: isDark ? alphaMuted : alphaSoft,
        ),
        blurRadius: radiusSM,
        offset: const Offset(0, radiusXS),
      ),
    ];
  }

  static List<BoxShadow> shadowSM(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: (isDark ? DSColors.black : DSColors.primary).withValues(
          alpha: isDark ? alphaMuted : alphaSoft,
        ),
        blurRadius: radiusMD,
        offset: const Offset(0, radiusXS),
      ),
    ];
  }

  static List<BoxShadow> shadowMD(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: (isDark ? DSColors.black : DSColors.primary).withValues(
          alpha: isDark ? alphaMuted : alphaSubtle,
        ),
        blurRadius: radiusLG,
        offset: const Offset(0, radiusSM),
      ),
    ];
  }

  static List<BoxShadow> shadowLG(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: (isDark ? DSColors.black : DSColors.primary).withValues(
          alpha: isDark ? alphaDisabled : alphaMuted,
        ),
        blurRadius: radiusXL,
        offset: const Offset(0, radiusMD),
      ),
    ];
  }

  static List<BoxShadow> shadowXL(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      BoxShadow(
        color: (isDark ? DSColors.black : DSColors.primary).withValues(
          alpha: isDark ? alphaOpaque : alphaMuted,
        ),
        blurRadius: shadowBlurHero,
        offset: shadowOffsetHero,
      ),
    ];
  }

  // ── Component Heights ─────────────────────────────────────────────────────
  static const double statCardHeight = 100.0;
  static const double scanButtonHeight = 150.0;
}
