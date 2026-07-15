import 'package:flutter/material.dart';

/// NavCheckr color system (default warm theme).
///
/// Usage rule: coral [unsafe] is for FILLS and ICONS only. For unsafe *text*
/// on cream, use [unsafeText] (a darker red) so small text still passes
/// WCAG AA contrast — this app is accessibility-focused, so contrast matters.
class AppColors {
  AppColors._();

  // Surfaces
  static const cream = Color(0xFFFFF8F3); // default background
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFFDEFE7);

  // Brand
  static const burgundy = Color(0xFF7A1238); // primary: headers, icons, selected
  static const burgundyDeep = Color(0xFF8B0E3A); // CTA gradient start
  static const coral = Color(0xFFFF5A4E); // CTA gradient end / unsafe fills

  // Status
  static const safe = Color(0xFF23A26D); // safe / resolved / positive
  static const caution = Color(0xFFF4A62A); // moderate / construction
  static const unsafe = Color(0xFFFF5A4E); // high risk (fills/icons)
  static const unsafeText = Color(0xFFB00726); // high risk (text, AA-safe on cream)

  // Accessibility
  static const accessBlue = Color(0xFF2563EB);
  static const accessViolet = Color(0xFF6C4FF6);

  // Text
  static const textPrimary = Color(0xFF241017);
  static const textSecondary = Color(0xFF6B5B60);
  static const divider = Color(0xFFEADCD4);

  /// Primary call-to-action gradient (burgundy -> coral).
  static const ctaGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [burgundyDeep, coral],
  );
}
