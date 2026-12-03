import 'package:material_ui/material_ui.dart';

/// Material Design 3 8dp spacing tokens.
abstract final class MdSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 16.0;
  static const double md = 24.0;
  static const double lg = 32.0;
  static const double xl = 48.0;
}

/// Material Design 3 & M3 Expressive 10-step corner radius tokens
/// (`references/tokens.md`).
abstract final class MdShape {
  static const double none = 0.0;
  static const double extraSmall = 4.0;
  static const double small = 8.0;
  static const double medium = 12.0;
  static const double large = 16.0;
  static const double largeIncreased = 20.0;
  static const double extraLarge = 28.0;
  static const double extraLargeIncreased = 32.0;
  static const double extraExtraLarge = 48.0;
  static const double full = 9999.0;

  static final BorderRadius extraSmallRadius = BorderRadius.circular(extraSmall);
  static final BorderRadius smallRadius = BorderRadius.circular(small);
  static final BorderRadius mediumRadius = BorderRadius.circular(medium);
  static final BorderRadius largeRadius = BorderRadius.circular(large);
  static final BorderRadius largeIncreasedRadius = BorderRadius.circular(largeIncreased);
  static final BorderRadius extraLargeRadius = BorderRadius.circular(extraLarge);
  static final BorderRadius extraLargeIncreasedRadius = BorderRadius.circular(extraLargeIncreased);
  static final BorderRadius extraExtraLargeRadius = BorderRadius.circular(extraExtraLarge);
  static final BorderRadius fullRadius = BorderRadius.circular(full);

  /// Optical roundness for nested containers: `inner = outer - padding`.
  static BorderRadius opticalInner(double outerRadius, double padding) {
    final inner = (outerRadius - padding).clamp(extraSmall, outerRadius);
    return BorderRadius.circular(inner);
  }
}

/// Material Design 3 Expressive motion tokens (`references/tokens.md`).
///
/// Spatial curves carry movement/resize/re-cornering (with subtle overshoot).
/// Effects curves carry color/opacity (damping 1.0, never overshoot).
abstract final class MdMotion {
  // Expressive Spatial (movement, resize, shape morph)
  static const Curve expressiveFastSpatial = Cubic(0.42, 1.67, 0.21, 0.90);
  static const Curve expressiveDefaultSpatial = Cubic(0.38, 1.21, 0.22, 1.00);
  static const Curve expressiveSlowSpatial = Cubic(0.39, 1.29, 0.35, 0.98);

  static const Duration fastSpatialDuration = Duration(milliseconds: 350);
  static const Duration defaultSpatialDuration = Duration(milliseconds: 500);
  static const Duration slowSpatialDuration = Duration(milliseconds: 650);

  // Expressive Effects (color, opacity — never overshoot)
  static const Curve expressiveFastEffects = Cubic(0.31, 0.94, 0.34, 1.00);
  static const Curve expressiveDefaultEffects = Cubic(0.34, 0.80, 0.34, 1.00);
  static const Curve expressiveSlowEffects = Cubic(0.34, 0.88, 0.34, 1.00);

  static const Duration fastEffectsDuration = Duration(milliseconds: 150);
  static const Duration defaultEffectsDuration = Duration(milliseconds: 200);
  static const Duration slowEffectsDuration = Duration(milliseconds: 300);

  // Legacy transition easing & duration (used for screen/page transitions)
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const Duration short4 = Duration(milliseconds: 200);
  static const Duration medium2 = Duration(milliseconds: 300);
  static const Duration medium3 = Duration(milliseconds: 350);
  static const Duration medium4 = Duration(milliseconds: 400);
}

/// Material Design 3 window size classes (`references/layout.md`).
enum MdWindowSizeClass {
  compact,
  medium,
  expanded,
  large,
  extraLarge;

  static const double mediumBreakpoint = 600.0;
  static const double expandedBreakpoint = 840.0;
  static const double largeBreakpoint = 1200.0;
  static const double extraLargeBreakpoint = 1600.0;
  static const double maxContentWidth = 1040.0;

  static MdWindowSizeClass fromWidth(double width) {
    if (width < mediumBreakpoint) return MdWindowSizeClass.compact;
    if (width < expandedBreakpoint) return MdWindowSizeClass.medium;
    if (width < largeBreakpoint) return MdWindowSizeClass.expanded;
    if (width < extraLargeBreakpoint) return MdWindowSizeClass.large;
    return MdWindowSizeClass.extraLarge;
  }

  bool get isCompact => this == MdWindowSizeClass.compact;
}

/// M3 Expressive emphasized type styles (`references/tokens.md`).
extension MdEmphasizedTypography on TextTheme {
  TextStyle? get emphasizedHeadlineSmall =>
      headlineSmall?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0);

  TextStyle? get emphasizedTitleLarge =>
      titleLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0);

  TextStyle? get emphasizedTitleMedium =>
      titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.15);

  TextStyle? get emphasizedTitleSmall =>
      titleSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.1);

  TextStyle? get emphasizedBodyLarge =>
      bodyLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.15);

  TextStyle? get emphasizedLabelLarge =>
      labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.1);
}
