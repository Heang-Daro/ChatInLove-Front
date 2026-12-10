import 'package:flutter/material.dart';

/// Figma Design Tokens for Love_In_Chat UI/UX Architecture.
/// Maps Figma Variable Collections (Colors, Spacing, Radius, Elevation, Typography).
abstract class FigmaTokens {
  // ── 1. Color Tokens (Figma Color Variables) ──────────────────────────────
  static const Color brandPrimary = Color(0xFFFF2A7A);
  static const Color brandSecondary = Color(0xFF9E00FF);
  static const Color brandAccent = Color(0xFFFF5252);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFFFF007A), Color(0xFF9E00FF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient accentGradient = LinearGradient(
    colors: [Color(0xFFFF2A7A), Color(0xFFFF5252)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Surface Tokens
  static const Color lightSurface = Colors.white;
  static const Color lightBackground = Color(0xFFF9FAFB);
  static const Color lightCard = Color(0xFFFFFFFF);

  static const Color darkSurface = Color(0xFF19131D);
  static const Color darkBackground = Color(0xFF0F0B10);
  static const Color darkCard = Color(0xFF221A28);

  // ── 2. Spacing Scale (Figma Auto-Layout Spacing) ──────────────────────────
  static const double space2 = 2.0;
  static const double space4 = 4.0;
  static const double space8 = 8.0;
  static const double space12 = 12.0;
  static const double space16 = 16.0;
  static const double space20 = 20.0;
  static const double space24 = 24.0;
  static const double space32 = 32.0;

  // ── 3. Border Radius Tokens (Figma Corner Radius) ─────────────────────────
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 14.0;
  static const double radiusLarge = 20.0;
  static const double radiusPill = 999.0;

  static final BorderRadius borderRadiusSmall = BorderRadius.circular(radiusSmall);
  static final BorderRadius borderRadiusMedium = BorderRadius.circular(radiusMedium);
  static final BorderRadius borderRadiusLarge = BorderRadius.circular(radiusLarge);
  static final BorderRadius borderRadiusPill = BorderRadius.circular(radiusPill);

  // ── 4. Elevation & Shadow Tokens (Figma Drop Shadows) ─────────────────────
  static final List<BoxShadow> shadowSoft = [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.04),
      blurRadius: 10,
      offset: const Offset(0, 4),
    ),
  ];

  static final List<BoxShadow> shadowBrand = [
    BoxShadow(
      color: brandPrimary.withValues(alpha: 0.3),
      blurRadius: 12,
      offset: const Offset(0, 4),
    ),
  ];

  // ── 5. Typography Scale (Figma Text Styles) ──────────────────────────────
  static const TextStyle display = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.bold,
    letterSpacing: -0.4,
    height: 1.3,
  );

  static const TextStyle title = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.3,
  );

  static const TextStyle body = TextStyle(
    fontSize: 14.5,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );
}
