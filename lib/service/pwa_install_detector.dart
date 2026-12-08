import 'package:flutter/foundation.dart';

import 'pwa_install_detector_stub.dart'
    if (dart.library.js_interop) 'pwa_install_detector_web.dart' as platform_io;
import 'pwa_install_service.dart';

enum IosInAppBrowser {
  none,
  telegram,
  messenger,
  facebook,
  instagram,
  otherIosWebView,
}

enum PwaMenuHintLocation {
  bottomRight,
  topRight,
}

@immutable
class PwaEnvironment {
  final bool isWeb;
  final bool isIos;
  final bool isStandalone;
  final bool canNativeInstall;
  final IosInAppBrowser inAppBrowser;
  final String currentUrl;

  const PwaEnvironment({
    required this.isWeb,
    required this.isIos,
    required this.isStandalone,
    required this.canNativeInstall,
    required this.inAppBrowser,
    required this.currentUrl,
  });

  bool get isInAppBrowser => inAppBrowser != IosInAppBrowser.none;

  /// Stage 1 blocker should appear only for iOS users opening inside an in-app
  /// browser before standalone installation.
  bool get shouldShowInAppBrowserBlocker =>
      isWeb && isIos && !isStandalone && isInAppBrowser;

  /// Stage 2 Safari banner should appear only for iOS Safari users not yet
  /// running in standalone mode.
  bool get shouldShowIosSafariInstallBanner =>
      isWeb && isIos && !isStandalone && !isInAppBrowser;

  PwaMenuHintLocation get menuHintLocation {
    switch (inAppBrowser) {
      case IosInAppBrowser.messenger:
      case IosInAppBrowser.facebook:
      case IosInAppBrowser.instagram:
        return PwaMenuHintLocation.topRight;
      case IosInAppBrowser.telegram:
      case IosInAppBrowser.otherIosWebView:
      case IosInAppBrowser.none:
        return PwaMenuHintLocation.bottomRight;
    }
  }

  String get inAppBrowserDisplayName {
    switch (inAppBrowser) {
      case IosInAppBrowser.telegram:
        return 'Telegram';
      case IosInAppBrowser.messenger:
        return 'Messenger';
      case IosInAppBrowser.facebook:
        return 'Facebook';
      case IosInAppBrowser.instagram:
        return 'Instagram';
      case IosInAppBrowser.otherIosWebView:
        return 'In-App Browser';
      case IosInAppBrowser.none:
        return 'Safari';
    }
  }
}

/// Detects iOS devices (including iPadOS desktop-mode user agents), standalone
/// PWA state, and iOS in-app browsers via `package:web` / `dart:js_interop`.
class PwaInstallDetector {
  PwaInstallDetector._();

  @visibleForTesting
  static PwaEnvironment? debugOverride;

  static PwaEnvironment detect() {
    if (debugOverride != null) return debugOverride!;
    if (!kIsWeb) {
      return const PwaEnvironment(
        isWeb: false,
        isIos: false,
        isStandalone: true,
        canNativeInstall: false,
        inAppBrowser: IosInAppBrowser.none,
        currentUrl: '',
      );
    }
    final raw = platform_io.readPlatformPwaSignals();
    return evaluate(
      isWeb: raw.isWeb,
      userAgent: raw.userAgent,
      platform: raw.platform,
      maxTouchPoints: raw.maxTouchPoints,
      displayModeStandalone: raw.displayModeStandalone,
      navigatorStandalone: raw.navigatorStandalone,
      canNativeInstall: PwaInstallService.canNativeInstall,
      currentUrl: raw.currentUrl,
    );
  }

  static final RegExp _classicIosPattern = RegExp(r'iPad|iPhone|iPod');
  static final RegExp _safariTokenPattern =
      RegExp(r'\bSafari/', caseSensitive: false);
  static final RegExp _thirdPartyIosBrowserPattern =
      RegExp(r'\b(CriOS|FxiOS|EdgiOS|OPiOS)\b', caseSensitive: false);

  /// Pure detection evaluator suitable for unit testing every user-agent and
  /// browser capability combination without a live DOM.
  static PwaEnvironment evaluate({
    required bool isWeb,
    required String userAgent,
    required String platform,
    required int maxTouchPoints,
    required bool displayModeStandalone,
    required bool navigatorStandalone,
    bool canNativeInstall = false,
    String currentUrl = '',
  }) {
    if (!isWeb) {
      return const PwaEnvironment(
        isWeb: false,
        isIos: false,
        isStandalone: true,
        canNativeInstall: false,
        inAppBrowser: IosInAppBrowser.none,
        currentUrl: '',
      );
    }

    final isIpadDesktopMode =
        (platform == 'MacIntel' || userAgent.contains('Macintosh')) &&
            maxTouchPoints > 1;
    final isExcludedDesktopOrAndroid =
        userAgent.contains('Android') || userAgent.contains('Windows');
    final isIos = !isExcludedDesktopOrAndroid &&
        (_classicIosPattern.hasMatch(userAgent) || isIpadDesktopMode);

    final isStandalone = displayModeStandalone || navigatorStandalone;
    final inApp = (isIos && !isStandalone)
        ? _detectIosInAppBrowser(userAgent)
        : IosInAppBrowser.none;

    return PwaEnvironment(
      isWeb: true,
      isIos: isIos,
      isStandalone: isStandalone,
      canNativeInstall: canNativeInstall && !isStandalone,
      inAppBrowser: inApp,
      currentUrl: currentUrl,
    );
  }

  static IosInAppBrowser _detectIosInAppBrowser(String userAgent) {
    final lower = userAgent.toLowerCase();

    // Check Messenger before generic Facebook tokens because Messenger iOS
    // user agents also include FBAN / FBAV identifiers.
    if (lower.contains('messenger')) {
      return IosInAppBrowser.messenger;
    }
    if (userAgent.contains('FBAN') ||
        userAgent.contains('FBAV') ||
        lower.contains('fb_iab')) {
      return IosInAppBrowser.facebook;
    }
    if (lower.contains('instagram')) {
      return IosInAppBrowser.instagram;
    }
    if (lower.contains('telegram') || lower.contains('tgwebapp')) {
      return IosInAppBrowser.telegram;
    }

    final hasSafari = _safariTokenPattern.hasMatch(userAgent);
    final isKnownThirdPartyBrowser =
        _thirdPartyIosBrowserPattern.hasMatch(userAgent);
    if (!hasSafari && !isKnownThirdPartyBrowser) {
      return IosInAppBrowser.otherIosWebView;
    }

    return IosInAppBrowser.none;
  }
}
