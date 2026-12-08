import 'dart:js_interop';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:web/web.dart' as web;

import 'pwa_install_detector_stub.dart' show RawPwaSignals;

export 'pwa_install_detector_stub.dart' show RawPwaSignals;

extension type _AppleStandaloneNavigator(JSObject _) implements JSObject {
  external bool? get standalone;
}

RawPwaSignals readPlatformPwaSignals() {
  if (!kIsWeb) {
    return const RawPwaSignals(
      isWeb: false,
      userAgent: '',
      platform: '',
      maxTouchPoints: 0,
      displayModeStandalone: true,
      navigatorStandalone: false,
      currentUrl: '',
    );
  }

  String userAgent = '';
  String platform = '';
  int maxTouchPoints = 0;
  bool displayModeStandalone = false;
  bool navigatorStandalone = false;
  String currentUrl = '';

  try {
    final nav = web.window.navigator;
    userAgent = nav.userAgent;
    platform = nav.platform;
    maxTouchPoints = nav.maxTouchPoints;
    navigatorStandalone =
        (_AppleStandaloneNavigator(nav as JSObject)).standalone ?? false;
  } catch (_) {}

  try {
    displayModeStandalone =
        web.window.matchMedia('(display-mode: standalone)').matches;
  } catch (_) {}

  try {
    currentUrl = web.window.location.href;
  } catch (_) {}

  return RawPwaSignals(
    isWeb: true,
    userAgent: userAgent,
    platform: platform,
    maxTouchPoints: maxTouchPoints,
    displayModeStandalone: displayModeStandalone,
    navigatorStandalone: navigatorStandalone,
    currentUrl: currentUrl,
  );
}
