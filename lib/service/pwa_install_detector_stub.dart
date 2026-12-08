import 'package:flutter/foundation.dart' show kIsWeb;

class RawPwaSignals {
  final bool isWeb;
  final String userAgent;
  final String platform;
  final int maxTouchPoints;
  final bool displayModeStandalone;
  final bool navigatorStandalone;
  final String currentUrl;

  const RawPwaSignals({
    required this.isWeb,
    required this.userAgent,
    required this.platform,
    required this.maxTouchPoints,
    required this.displayModeStandalone,
    required this.navigatorStandalone,
    required this.currentUrl,
  });
}

RawPwaSignals readPlatformPwaSignals() {
  return RawPwaSignals(
    isWeb: kIsWeb,
    userAgent: '',
    platform: '',
    maxTouchPoints: 0,
    displayModeStandalone: !kIsWeb,
    navigatorStandalone: false,
    currentUrl: '',
  );
}
