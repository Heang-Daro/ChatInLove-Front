import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Screen device layout categories for ChatInLove responsive UI.
enum DeviceLayoutType {
  /// Phone layout: single-column with bottom navigation bar.
  /// On mobile devices (Android/iOS, native or web/PWA), determined by
  /// shortestSide < 600 so rotating a phone does NOT switch to tablet/PC UI.
  phone,

  /// Tablet Portrait layout (768px <= width < 900px): left NavigationRail + 1-column detail.
  tabletPortrait,

  /// Desktop / Tablet Landscape layout (>= 900px): 3-pane master-detail split view.
  desktop,
}

/// Centralized Responsive Breakpoint Utilities for ChatInLove.
class ResponsiveBreakpoints {
  static const double phoneMax = 768.0;
  static const double mobileShortestSideMax = 600.0;
  static const double desktopMin = 900.0;
  static const double expandedRailMin = 1440.0;

  static const double navRailWidth = 76.0;
  static const double expandedNavRailWidth = 188.0;
  static const double sidebarWidth = 340.0;
  static const double maxFormWidth = 440.0;
  static const double maxPaddedContentWidth = 640.0;
  static const double maxMessageBubbleWidth = 480.0;

  /// True on Android/iOS native apps as well as mobile web browsers / PWAs.
  static bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static DeviceLayoutType getLayoutType(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;

    // On phones (portrait or rotated landscape), keep the standard phone UI.
    // Checking shortestSide ensures rotation never triggers tablet/PC layout.
    if (_isMobilePlatform) {
      if (size.shortestSide < mobileShortestSideMax) {
        return DeviceLayoutType.phone;
      }
    } else if (width < phoneMax) {
      return DeviceLayoutType.phone;
    }

    if (width < desktopMin) {
      return DeviceLayoutType.tabletPortrait;
    } else {
      return DeviceLayoutType.desktop;
    }
  }

  static bool isExpandedRail(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= expandedRailMin;

  static bool isPhone(BuildContext context) =>
      getLayoutType(context) == DeviceLayoutType.phone;

  static bool isTabletPortrait(BuildContext context) =>
      getLayoutType(context) == DeviceLayoutType.tabletPortrait;

  static bool isDesktop(BuildContext context) =>
      getLayoutType(context) == DeviceLayoutType.desktop;

  static double getMessageMaxWidth(
    BuildContext context, {
    double? availableWidth,
  }) {
    final isWide = !isPhone(context);
    final width = availableWidth ?? MediaQuery.sizeOf(context).width;
    if (!isWide) {
      final target = width * 0.75;
      return target > maxMessageBubbleWidth ? maxMessageBubbleWidth : target;
    }
    final target = width * 0.68;
    const double wideMax = 540.0;
    return target > wideMax ? wideMax : target;
  }
}

/// Responsive Builder widget that supplies layout mode and constraints.
class ResponsiveLayout extends StatelessWidget {
  final Widget Function(BuildContext context, DeviceLayoutType layoutType)
      builder;

  const ResponsiveLayout({
    super.key,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final layoutType = ResponsiveBreakpoints.getLayoutType(context);
    return builder(context, layoutType);
  }
}
