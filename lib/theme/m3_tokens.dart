import 'package:flutter/material.dart';

/// Material Design 3 8dp spacing tokens.
abstract final class MdSpacing {
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 16.0;
  static const double md = 24.0;
  static const double lg = 32.0;
  static const double xl = 48.0;
}

/// Material Design 3 corner radius tokens.
abstract final class MdShape {
  static const double extraSmall = 4.0;
  static const double small = 8.0;
  static const double medium = 12.0;
  static const double large = 16.0;
  static const double extraLarge = 28.0;
  static const double full = 9999.0;

  static final BorderRadius extraSmallRadius = BorderRadius.circular(extraSmall);
  static final BorderRadius smallRadius = BorderRadius.circular(small);
  static final BorderRadius mediumRadius = BorderRadius.circular(medium);
  static final BorderRadius largeRadius = BorderRadius.circular(large);
  static final BorderRadius extraLargeRadius = BorderRadius.circular(extraLarge);
  static final BorderRadius fullRadius = BorderRadius.circular(full);
}

/// Material Design 3 emphasized motion curves and transition durations.
abstract final class MdMotion {
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const Duration short4 = Duration(milliseconds: 200);
  static const Duration medium2 = Duration(milliseconds: 300);
  static const Duration medium3 = Duration(milliseconds: 350);
  static const Duration medium4 = Duration(milliseconds: 400);
}

/// Material Design 3 window size classes.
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
