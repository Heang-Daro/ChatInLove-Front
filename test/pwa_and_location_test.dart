import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/service/DeviceLocationService.dart';
import 'package:love_in_chat/service/StompService.dart';
import 'package:love_in_chat/service/notification/WebCallNotificationAdapter.dart';
import 'package:love_in_chat/service/pwa_install_detector.dart';
import 'package:love_in_chat/service/web_notification.dart' as web_notif;
import 'package:love_in_chat/widget/pwa_onboarding_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CallRegistry().clear();
    CallOverlayController.closeCall();
  });

  test(
    'WebCallNotificationAdapter routes push offer to IncomingCall UI without auto-answering CallOverlayController',
    () async {
      final signaling = CallSignalingService(
        stomp: StompService(),
        localUserId: 'user-callee',
      );
      final receivedOffers = <Map<String, dynamic>>[];
      final sub = signaling.onIncomingCall.stream.listen(receivedOffers.add);

      final adapter = WebCallNotificationAdapter()
        ..debugSignalingService = signaling;

      await adapter.showIncomingCall({
        'type': 'CALL_OFFER',
        'callSessionId': 'sess-pwa-1',
        'conversationId': 'conv-1',
        'fromUserId': 'user-caller',
        'callerName': 'Alice',
        'callType': 'AUDIO',
        'sdp': {'type': 'offer', 'sdp': 'v=0...'},
      });

      await Future<void>.delayed(Duration.zero);

      expect(CallOverlayController.isShowing, isFalse);
      expect(receivedOffers, hasLength(1));
      expect(receivedOffers.first['callSessionId'], equals('sess-pwa-1'));

      await sub.cancel();
      signaling.dispose();
    },
  );

  test(
    'LocationFetchOutcome and WebCallNotificationEvent expose structured state cleanly',
    () {
      const disabledOutcome = LocationFetchOutcome(
        failureReason: LocationFailureReason.serviceDisabled,
      );
      expect(disabledOutcome.isSuccess, isFalse);
      expect(
        disabledOutcome.failureReason,
        equals(LocationFailureReason.serviceDisabled),
      );

      const notifEvent = web_notif.WebCallNotificationEvent(
        action: 'decline',
        payload: {'callSessionId': 'sess-2'},
      );
      expect(notifEvent.action, equals('decline'));
      expect(notifEvent.payload['callSessionId'], equals('sess-2'));
    },
  );

  group('PwaInstallDetector', () {
    test('detects iPhone Safari as Stage 2 eligible', () {
      final env = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
        currentUrl: 'https://chat-in-love-front.vercel.app/',
      );
      expect(env.isIos, isTrue);
      expect(env.isStandalone, isFalse);
      expect(env.isInAppBrowser, isFalse);
      expect(env.shouldShowInAppBrowserBlocker, isFalse);
      expect(env.shouldShowIosSafariInstallBanner, isTrue);
    });

    test('detects iPadOS desktop-mode user agent via maxTouchPoints > 1', () {
      final env = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15',
        platform: 'MacIntel',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(env.isIos, isTrue);
      expect(env.shouldShowIosSafariInstallBanner, isTrue);
    });

    test('suppresses all prompts when running in standalone PWA mode', () {
      final byMatchMedia = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) Mobile/15E148 Safari/604.1',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: true,
        navigatorStandalone: false,
      );
      final byNavigator = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) Mobile/15E148 Safari/604.1',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: true,
      );
      for (final env in [byMatchMedia, byNavigator]) {
        expect(env.isStandalone, isTrue);
        expect(env.shouldShowInAppBrowserBlocker, isFalse);
        expect(env.shouldShowIosSafariInstallBanner, isFalse);
      }
    });

    test('detects Telegram, Messenger, Facebook, Instagram, and generic iOS WebViews', () {
      final telegram = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 Telegram',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(telegram.inAppBrowser, equals(IosInAppBrowser.telegram));
      expect(telegram.menuHintLocation, equals(PwaMenuHintLocation.bottomRight));
      expect(telegram.shouldShowInAppBrowserBlocker, isTrue);

      final messenger = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 [FBAN/MessengerForiOS;FBAV/450.0]',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(messenger.inAppBrowser, equals(IosInAppBrowser.messenger));
      expect(messenger.menuHintLocation, equals(PwaMenuHintLocation.topRight));

      final facebook = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 [FBAN/FBIOS;FBAV/450.0]',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(facebook.inAppBrowser, equals(IosInAppBrowser.facebook));
      expect(facebook.menuHintLocation, equals(PwaMenuHintLocation.topRight));

      final instagram = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) Instagram 320.0.0.10',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(instagram.inAppBrowser, equals(IosInAppBrowser.instagram));

      final webView = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(webView.inAppBrowser, equals(IosInAppBrowser.otherIosWebView));
      expect(webView.shouldShowInAppBrowserBlocker, isTrue);
    });

    test('excludes Android and non-web targets from iOS onboarding', () {
      final android = PwaInstallDetector.evaluate(
        isWeb: true,
        userAgent:
            'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/125.0.0.0 Mobile Safari/537.36',
        platform: 'Linux armv8l',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(android.isIos, isFalse);
      expect(android.shouldShowInAppBrowserBlocker, isFalse);
      expect(android.shouldShowIosSafariInstallBanner, isFalse);

      final nativeApp = PwaInstallDetector.evaluate(
        isWeb: false,
        userAgent: 'iPhone',
        platform: 'iPhone',
        maxTouchPoints: 5,
        displayModeStandalone: false,
        navigatorStandalone: false,
      );
      expect(nativeApp.shouldShowInAppBrowserBlocker, isFalse);
      expect(nativeApp.shouldShowIosSafariInstallBanner, isFalse);
    });
  });

  group('PwaOnboardingOverlay widgets', () {
    testWidgets('suppresses all prompts in standalone PWA mode', (tester) async {
      const standaloneEnv = PwaEnvironment(
        isWeb: true,
        isIos: true,
        isStandalone: true,
        canNativeInstall: false,
        inAppBrowser: IosInAppBrowser.none,
        currentUrl: 'https://chat-in-love-front.vercel.app/',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PwaOnboardingOverlay(
              debugEnvironmentOverride: standaloneEnv,
              child: Text('Main App'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Main App'), findsOneWidget);
      expect(find.text('Open in Safari'), findsNothing);
      expect(find.text('Install In Love'), findsNothing);
    });

    testWidgets('Stage 1 shows Open in Safari overlay, Copy Link, and dismiss', (tester) async {
      String? copiedClipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedClipboard = (call.arguments as Map)['text']?.toString();
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      const telegramEnv = PwaEnvironment(
        isWeb: true,
        isIos: true,
        isStandalone: false,
        canNativeInstall: false,
        inAppBrowser: IosInAppBrowser.telegram,
        currentUrl: 'https://chat-in-love-front.vercel.app/chat/123',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PwaOnboardingOverlay(
              debugEnvironmentOverride: telegramEnv,
              child: Text('App Body'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Open in Safari'), findsOneWidget);
      expect(find.text('Opened in Telegram'), findsOneWidget);
      expect(find.text('Copy Link'), findsOneWidget);

      await tester.tap(find.text('Copy Link'));
      await tester.pump();
      expect(
        copiedClipboard,
        equals('https://chat-in-love-front.vercel.app/chat/123'),
      );
      expect(find.text('Link Copied!'), findsOneWidget);

      await tester.tap(find.text('Continue here anyway'));
      await tester.pump();
      expect(find.text('Open in Safari'), findsNothing);
    });

    testWidgets(
      'Stage 2 persists Later dismissal in SharedPreferences and opens 3-step bottom sheet with pulsing Share arrow',
      (tester) async {
        const safariEnv = PwaEnvironment(
          isWeb: true,
          isIos: true,
          isStandalone: false,
          canNativeInstall: false,
          inAppBrowser: IosInAppBrowser.none,
          currentUrl: 'https://chat-in-love-front.vercel.app/',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PwaOnboardingOverlay(
                debugEnvironmentOverride: safariEnv,
                child: Text('App Body'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Install In Love'), findsOneWidget);
        expect(find.text('Install App'), findsOneWidget);

        await tester.tap(find.text('Install App'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(find.text('Install In Love on iPhone'), findsOneWidget);
        expect(find.text('1. Tap the Share icon'), findsOneWidget);
        expect(find.text('2. Tap "Add to Home Screen"'), findsOneWidget);
        expect(find.text('3. Tap "Add"'), findsOneWidget);
        expect(find.text('Tap Share button below'), findsOneWidget);

        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.text('Install App'), findsOneWidget);

        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(find.text('Install App'), findsNothing);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt(pwaIosBannerDismissedAtKey), isNotNull);

        // Reload simulation: banner stays hidden across reloads.
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PwaOnboardingOverlay(
                key: ValueKey('reload'),
                debugEnvironmentOverride: safariEnv,
                child: Text('App Body'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Install App'), findsNothing);
      },
    );
  });
}
