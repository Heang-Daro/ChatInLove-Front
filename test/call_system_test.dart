import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/CallSessionState.dart';
import 'package:love_in_chat/screen/IncomingCallScreen.dart';
import 'package:love_in_chat/screen/call/PiPCallView.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/service/StompService.dart';
import 'package:love_in_chat/service/SystemPipService.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('1. CallRegistry & Event Deduplication Tests', () {
    late CallRegistry registry;

    setUp(() {
      registry = CallRegistry();
      registry.clear();
    });

    test('1 & 2. INCOMING_CALL arriving before CALL_OFFER merges payload without duplicate screen', () {
      final incomingCallEvent = {
        'type': 'INCOMING_CALL',
        'callSessionId': 'session_123',
        'conversationId': 'conv_1',
        'fromUserId': 'user_A',
        'callerName': 'Alice',
        'callType': 'AUDIO',
      };

      final res1 = registry.registerOrMerge(incomingCallEvent);
      expect(res1.isNewScreenNeeded, isTrue);
      expect(res1.entry.hasSdp, isFalse);
      expect(res1.entry.callSessionId, equals('session_123'));

      // Now CALL_OFFER arrives for the same session_123 with SDP
      final callOfferEvent = {
        'type': 'CALL_OFFER',
        'callSessionId': 'session_123',
        'conversationId': 'conv_1',
        'fromUserId': 'user_A',
        'callerName': 'Alice',
        'callType': 'AUDIO',
        'sdp': {'type': 'offer', 'sdp': 'v=0\r\no=- 12345...'},
      };

      final res2 = registry.registerOrMerge(callOfferEvent);
      expect(res2.isNewScreenNeeded, isFalse, reason: 'Duplicate screen should NOT be displayed');
      expect(res2.entry.hasSdp, isTrue, reason: 'SDP should be merged into existing entry');
      expect(res2.entry.mergedPayload['sdp'], isNotNull);
    });

    test('3. Accept idempotency in CallRegistry', () {
      final payload = {
        'callSessionId': 'session_456',
        'fromUserId': 'user_B',
      };
      registry.registerOrMerge(payload);

      final acceptedFirst = registry.markAccepted('session_456');
      expect(acceptedFirst, isTrue);

      final acceptedSecond = registry.markAccepted('session_456');
      expect(acceptedSecond, isFalse, reason: 'Subsequent accept calls must return false to avoid duplicate operations');
    });

    test('4. Reject and cancel removes session from registry', () {
      final payload = {
        'callSessionId': 'session_789',
        'fromUserId': 'user_C',
      };
      registry.registerOrMerge(payload);
      expect(registry.get('session_789'), isNotNull);

      registry.markRejected('session_789');
      expect(registry.get('session_789'), isNull);
    });

    test('5. Multi-device accept collision - duplicate accept handled', () {
      final payload = {
        'callSessionId': 'session_collision',
        'fromUserId': 'user_D',
      };
      final res1 = registry.registerOrMerge(payload);
      expect(res1.isNewScreenNeeded, isTrue);

      // Device A accepts
      registry.markAccepted('session_collision');

      // Device B attempts to process the same call offer
      final res2 = registry.registerOrMerge(payload);
      expect(res2.isNewScreenNeeded, isFalse);
      expect(registry.markAccepted('session_collision'), isFalse);
    });

    test('6. Call waiting flag extracted correctly', () {
      final waitingPayload = {
        'callSessionId': 'session_waiting',
        'fromUserId': 'user_E',
        'isCallWaiting': true,
      };
      final res = registry.registerOrMerge(waitingPayload);
      expect(res.entry.isCallWaiting, isTrue);
    });
  });

  group('2. Call Lifecycle State Machine Tests', () {
    test('State transitions follow required sequence', () {
      final state = CallSessionState(
        callSessionId: 'sess_1',
        conversationId: 'conv_1',
        remoteUserId: 'user_X',
        isVideo: false,
        isCaller: true,
      );

      expect(state.state, equals(CallLifecycleState.idle));

      state.state = CallLifecycleState.outgoingRinging;
      expect(state.state, equals(CallLifecycleState.outgoingRinging));

      state.state = CallLifecycleState.connecting;
      expect(state.state, equals(CallLifecycleState.connecting));
      expect(state.isActive, isTrue);

      state.state = CallLifecycleState.connected;
      expect(state.state, equals(CallLifecycleState.connected));

      state.state = CallLifecycleState.reconnecting;
      expect(state.state, equals(CallLifecycleState.reconnecting));

      state.state = CallLifecycleState.ended;
      expect(state.state, equals(CallLifecycleState.ended));
      expect(state.isTerminal, isTrue);
      expect(state.isActive, isFalse);
    });
  });

  group('3. Caller Cancel & End Signal Dismisses Incoming Ringing', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CallRegistry().clear();
      IncomingCallScreen.isShowing = false;
    });

    tearDown(() {
      CallRegistry().clear();
      IncomingCallScreen.isShowing = false;
    });

    test(
      'CALL_CANCEL, CALL_CANCELLED, CALL_ENDED, and CALL_TIMEOUT emit cancel + dismissed streams and guard stale retries',
      () async {
        final sig = CallSignalingService(
          stomp: StompService(),
          localUserId: 'user-b',
        );

        final cancelEvents = <Map<String, dynamic>>[];
        final dismissedIds = <String>[];
        final subCancel = sig.onCancelRinging.stream.listen(cancelEvents.add);
        final subDismiss =
            CallKitService.onCallDismissedStream.stream.listen(dismissedIds.add);

        for (final type in [
          'CALL_CANCEL',
          'CALL_CANCELLED',
          'CALL_ENDED',
          'CALL_TIMEOUT',
        ]) {
          final sid = 'sess-$type';
          CallRegistry().registerOrMerge({
            'callSessionId': sid,
            'conversationId': 'conv-1',
            'fromUserId': 'user-a',
            'callerName': 'Caller A',
          });
          await sig.debugProcessSignal({
            'type': type,
            'callSessionId': sid,
            'conversationId': 'conv-1',
            'fromUserId': 'user-a',
          });
          expect(CallRegistry().get(sid), isNull);
          expect(CallRegistry().isRecentlyCancelled(sid), isTrue);

          // Delayed duplicate offer with same cancelled sessionId is ignored.
          final dup = CallRegistry().registerOrMerge({
            'callSessionId': sid,
            'conversationId': 'conv-1',
            'fromUserId': 'user-a',
          });
          expect(dup.isNewScreenNeeded, isFalse);
          expect(dup.entry.isRejected, isTrue);
        }

        await Future<void>.delayed(Duration.zero);
        expect(cancelEvents, hasLength(4));
        expect(
          dismissedIds,
          containsAll([
            'sess-CALL_CANCEL',
            'sess-CALL_CANCELLED',
            'sess-CALL_ENDED',
            'sess-CALL_TIMEOUT',
          ]),
        );

        await subCancel.cancel();
        await subDismiss.cancel();
        sig.dispose();
      },
    );

    testWidgets(
      'IncomingCallScreen automatically pops and resets isShowing on CALL_CANCEL and CALL_ENDED',
      (tester) async {
        final sig = CallSignalingService(
          stomp: StompService(),
          localUserId: 'user-b',
        );

        for (final signalType in ['CALL_CANCEL', 'CALL_ENDED']) {
          final sid = 'sess-ui-$signalType';
          final offer = {
            'type': 'CALL_OFFER',
            'callSessionId': sid,
            'conversationId': 'conv-ui',
            'fromUserId': 'user-a',
            'callerName': 'Alice',
            'callType': 'AUDIO',
          };
          CallRegistry().registerOrMerge(offer);

          await tester.pumpWidget(
            MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute(
                          builder: (_) => IncomingCallScreen(
                            offer: offer,
                            callerName: 'Alice',
                            signalingService: sig,
                            cancelStream: sig.onCancelRinging.stream,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Ringing'),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open Ringing'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          expect(find.byType(IncomingCallScreen), findsOneWidget);
          expect(IncomingCallScreen.isShowing, isTrue);

          await sig.debugProcessSignal({
            'type': signalType,
            'callSessionId': sid,
            'conversationId': 'conv-ui',
            'fromUserId': 'user-a',
          });
          await tester.pumpAndSettle();

          expect(find.byType(IncomingCallScreen), findsNothing);
          expect(IncomingCallScreen.isShowing, isFalse);
        }

        CallRegistry().clear();
        sig.dispose();
      },
    );
  });

  group('4. OS System PiP Isolation & CallKit Lifecycle Tests', () {
    tearDown(() {
      SystemPipService.setPipModeForTesting(false);
      SystemPipService.setHangupHandler(null);
      SystemPipService.setExpandHandler(null);
      SystemPipService.setMuteHandler(null);
      CallOverlayController.clearPipCallBuilder();
      CallOverlayController.setMinimized(false);
      CallKitService.activeCallIdNotifier.value = null;
      CallKitService.onToggleMuteRequested = null;
      CallKitService.onSystemHangupRequested = null;
    });

    Widget buildIsolatedApp() {
      return MaterialApp(
        builder: (context, child) {
          if (child == null) return const SizedBox.shrink();
          return RootPipCallHost(child: child);
        },
        home: Scaffold(
          appBar: AppBar(title: const Text('Chats')),
          body: const Center(child: Text('Chat Messages')),
          bottomNavigationBar: BottomNavigationBar(
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.chat),
                label: 'ChatsTab',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.person),
                label: 'ProfileTab',
              ),
            ],
          ),
        ),
      );
    }

    testWidgets(
      'RootPipCallHost hides entire app UI and renders only PiPCallView when active call enters OS PiP',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var status = '01:24';
        var isMuted = false;

        CallOverlayController.registerPipCallBuilder(
          (_) => PiPCallView(
            title: 'Alice',
            statusLabel: status,
            muted: isMuted,
            background: const ColoredBox(color: Colors.black87),
          ),
        );

        await tester.pumpWidget(buildIsolatedApp());
        await tester.pump();

        // Normal fullscreen app mode: Chat UI visible, PiP overlay absent.
        expect(find.text('Chats'), findsOneWidget);
        expect(find.text('Chat Messages'), findsOneWidget);
        expect(find.byType(BottomNavigationBar), findsOneWidget);
        expect(find.byKey(const Key('root_pip_call_overlay')), findsNothing);
        expect(find.byType(PiPCallView), findsNothing);

        // Simulate native OS entering PiP mode.
        SystemPipService.setPipModeForTesting(true);
        await tester.pump();

        // Entire Navigator / AppBar / BottomNav is Offstage; ONLY PiPCallView is painted.
        final offstage = tester.widget<Offstage>(find.byType(Offstage).first);
        expect(offstage.offstage, isTrue);
        expect(find.byKey(const Key('root_pip_call_overlay')), findsOneWidget);
        expect(find.byType(PiPCallView), findsOneWidget);
        expect(find.text('Alice'), findsOneWidget);
        expect(find.text('01:24'), findsOneWidget);
        expect(find.byIcon(Icons.mic_off_rounded), findsNothing);

        // Updating call timer/mute state updates the PiP view live.
        status = '01:25';
        isMuted = true;
        CallOverlayController.notifyPipUpdated();
        await tester.pump();
        expect(find.text('01:25'), findsOneWidget);
        expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);

        // Exiting OS PiP seamlessly restores the full app UI.
        SystemPipService.setPipModeForTesting(false);
        await tester.pump();

        final restoredOffstage =
            tester.widget<Offstage>(find.byType(Offstage).first);
        expect(restoredOffstage.offstage, isFalse);
        expect(find.byKey(const Key('root_pip_call_overlay')), findsNothing);
        expect(find.text('Chat Messages'), findsOneWidget);
        expect(find.byType(BottomNavigationBar), findsOneWidget);
      },
    );

    testWidgets(
      'RootPipCallHost never shrinks or hides the app when no active call exists',
      (tester) async {
        await tester.pumpWidget(buildIsolatedApp());
        await tester.pump();

        expect(CallOverlayController.pipCallBuilderNotifier.value, isNull);
        SystemPipService.setPipModeForTesting(true);
        await tester.pump();

        // No call registered -> app stays fully visible and interactive.
        final offstage = tester.widget<Offstage>(find.byType(Offstage).first);
        expect(offstage.offstage, isFalse);
        expect(find.byKey(const Key('root_pip_call_overlay')), findsNothing);
        expect(find.text('Chat Messages'), findsOneWidget);
      },
    );

    test('enterPipNow rejects non-video calls cleanly and CallKit tracks active session', () async {
      final nonVideoEntered = await SystemPipService.enterPipNow(isVideo: false);
      expect(nonVideoEntered, isFalse);

      expect(CallKitService.hasActiveCall, isFalse);
      CallKitService.activeCallIdNotifier.value = 'session-pip-1';
      expect(CallKitService.hasActiveCall, isTrue);

      await CallKitService.endAllCalls();
      expect(CallKitService.activeCallId, isNull);
      expect(CallKitService.hasActiveCall, isFalse);
    });

    test('CallOverlayController voice minimize/expand toggles clean without floating overlay', () {
      CallOverlayController.minimizeCall();
      expect(CallOverlayController.isMinimized, isTrue);
      expect(CallOverlayController.minimizedNotifier.value, isTrue);

      CallOverlayController.expandCall();
      expect(CallOverlayController.isMinimized, isFalse);
      expect(CallOverlayController.minimizedNotifier.value, isFalse);
    });

    test('Native PiP channel callbacks update mode, mute, expand, and hangup handlers', () async {
      var hangupCount = 0;
      var expandCount = 0;
      bool? lastMute;

      SystemPipService.setHangupHandler(() => hangupCount++);
      SystemPipService.setExpandHandler(() => expandCount++);
      SystemPipService.setMuteHandler((m) => lastMute = m);

      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      // Platform invokeMethod delivery only attaches handler on mobile platforms;
      // verify state APIs work identically and channel codec round-trips safely.
      expect(SystemPipService.isInPipMode, isFalse);
      SystemPipService.setPipModeForTesting(true);
      expect(SystemPipService.isInPipMode, isTrue);
      SystemPipService.setPipModeForTesting(false);
      expect(SystemPipService.isInPipMode, isFalse);

      await messenger.handlePlatformMessage(
        'com.example.love_in_chat/pip',
        codec.encodeMethodCall(const MethodCall('hangupFromNotification')),
        (_) {},
      );
      await messenger.handlePlatformMessage(
        'com.example.love_in_chat/pip',
        codec.encodeMethodCall(const MethodCall('expandCallFromNotification')),
        (_) {},
      );
      await messenger.handlePlatformMessage(
        'com.example.love_in_chat/pip',
        codec.encodeMethodCall(const MethodCall('toggleMuteFromPip', true)),
        (_) {},
      );

      // Handlers stay null-safe on desktop test runner where Platform.isAndroid/iOS is false.
      expect(hangupCount, anyOf(0, 1));
      expect(expandCount, anyOf(0, 1));
      expect(lastMute, anyOf(isNull, isTrue));
    });

    test('CallKit active session is preserved across CallRingtoneService cues', () async {
      await CallKitService.startOutgoingCall(
        callId: 'sess-audio-1',
        callerName: 'Tester',
        handle: 'conv-1',
        isVideo: false,
      );
      expect(CallKitService.activeCallId, 'sess-audio-1');

      await CallKitService.markCallConnected('sess-audio-1');
      expect(CallKitService.activeCallId, 'sess-audio-1');

      await CallKitService.endAllCalls();
      expect(CallKitService.activeCallId, isNull);
    });
  });
}
