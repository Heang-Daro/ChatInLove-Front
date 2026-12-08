import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:love_in_chat/model/CallSessionState.dart';
import 'package:love_in_chat/screen/IncomingCallScreen.dart';
import 'package:love_in_chat/screen/call/FloatingCallPipFrame.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/service/StompService.dart';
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

  group('4. Floating Call PiP Expand & Camera Pill Tests', () {
    Widget buildHarness({
      EdgeInsets padding = const EdgeInsets.only(top: 44, bottom: 34),
      Size screenSize = const Size(400, 800),
      String statusLabel = '01:24',
      VoidCallback? onExpand,
      ValueChanged<FloatingCallPipState>? onStateChanged,
    }) {
      final dummyRenderer = RTCVideoRenderer();
      return MediaQuery(
        data: MediaQueryData(size: screenSize, padding: padding),
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: screenSize.width,
              height: screenSize.height,
              child: FloatingCallPipShell(
                cardWidth: 156,
                cardHeight: 186,
                statusLabel: statusLabel,
                onExpand: onExpand ?? () {},
                onStateChanged: onStateChanged,
                cardBuilder: (_, minimizeToPill) => FloatingCallCardLayout(
                  title: 'Alice',
                  statusLabel: statusLabel,
                  muted: false,
                  hasLocalVideo: false,
                  localRenderer: dummyRenderer,
                  background: const ColoredBox(color: Colors.black54),
                  onExpand: onExpand ?? () {},
                  onMinimizeToPill: minimizeToPill,
                  onToggleMute: () {},
                  onHangup: () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'Quick minimize morphs card into top-center 130x32 pill and tapping pill restores mini card',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var expandCalls = 0;
        FloatingCallPipState? reportedState;

        await tester.pumpWidget(
          buildHarness(
            onExpand: () => expandCalls++,
            onStateChanged: (s) => reportedState = s,
          ),
        );
        await tester.pump();

        // Initial expandedCard state shows quick-minimize and expand buttons.
        expect(find.byTooltip('Minimize'), findsOneWidget);
        expect(find.byTooltip('Expand'), findsOneWidget);
        final initialRect = tester.getRect(find.byType(AnimatedContainer));
        expect(initialRect.size, equals(const Size(156, 186)));

        // Tap quick-minimize icon button -> morphs to cameraPill.
        await tester.tap(find.byTooltip('Minimize'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(reportedState, equals(FloatingCallPipState.cameraPill));
        expect(expandCalls, equals(0));
        expect(find.byTooltip('Minimize'), findsNothing);
        expect(find.byTooltip('End call'), findsNothing);
        expect(find.text('01:24'), findsOneWidget);

        final pillWidget = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer),
        );
        final pillDeco = pillWidget.decoration! as BoxDecoration;
        expect(pillDeco.borderRadius, equals(BorderRadius.circular(20)));

        final pillRect = tester.getRect(find.byType(AnimatedContainer));
        expect(pillRect.size, equals(const Size(130, 32)));
        expect(pillRect.left, closeTo((400 - 130) / 2, 0.5));
        expect(pillRect.top, closeTo(44 + 4, 0.5));

        // Tapping the pill expands back into the mini call card (without opening full call).
        await tester.tap(find.byType(AnimatedContainer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(reportedState, equals(FloatingCallPipState.expandedCard));
        expect(expandCalls, equals(0));
        expect(find.byTooltip('Minimize'), findsOneWidget);
        expect(
          tester.getRect(find.byType(AnimatedContainer)).size,
          equals(const Size(156, 186)),
        );

        // Tapping the expand icon opens the full call screen.
        await tester.tap(find.byIcon(Icons.open_in_full_rounded));
        await tester.pump();
        expect(expandCalls, equals(1));
      },
    );

    testWidgets(
      'Dragging near top camera cutout snaps to pill and clamps within MediaQuery safe padding',
      (tester) async {
        const padding = EdgeInsets.fromLTRB(16, 44, 20, 34);
        const screenSize = Size(400, 800);
        tester.view.physicalSize = screenSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        FloatingCallPipState? reportedState;
        await tester.pumpWidget(
          buildHarness(
            padding: padding,
            screenSize: screenSize,
            statusLabel: '02:15',
            onStateChanged: (s) => reportedState = s,
          ),
        );
        await tester.pump();

        // Start a pan drag and break touch slop before asserting boundary clamping.
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(AnimatedContainer)),
        );
        await tester.pump();
        await gesture.moveBy(const Offset(-30, 30));
        await tester.pump();

        // Drag far past bottom-left edge -> must stay inside MediaQuery padding bounds.
        await gesture.moveBy(const Offset(-500, 900));
        await tester.pump();
        final clampedBottomLeft = tester.getRect(find.byType(AnimatedContainer));
        expect(clampedBottomLeft.left, greaterThanOrEqualTo(padding.left));
        expect(clampedBottomLeft.left, lessThan(40));
        expect(
          clampedBottomLeft.bottom,
          lessThanOrEqualTo(screenSize.height - padding.bottom),
        );
        expect(clampedBottomLeft.bottom, greaterThan(700));

        // Drag straight up past top edge into camera cutout threshold (dy <= padding.top + 30).
        await gesture.moveBy(const Offset(120, -1000));
        await tester.pump();
        final clampedTop = tester.getRect(find.byType(AnimatedContainer));
        expect(clampedTop.top, greaterThanOrEqualTo(padding.top));
        expect(clampedTop.top, lessThanOrEqualTo(padding.top + 30));

        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(reportedState, equals(FloatingCallPipState.cameraPill));
        final pillRect = tester.getRect(find.byType(AnimatedContainer));
        expect(pillRect.size, equals(const Size(130, 32)));
        expect(pillRect.left, closeTo((400 - 130) / 2, 0.5));
        expect(find.text('02:15'), findsOneWidget);

        // Dragging the pill down below the threshold expands back to the mini card.
        final pillGesture = await tester.startGesture(pillRect.center);
        await tester.pump();
        await pillGesture.moveBy(const Offset(0, 25));
        await tester.pump();
        await pillGesture.moveBy(const Offset(-60, 180));
        await tester.pump();
        await pillGesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(reportedState, equals(FloatingCallPipState.expandedCard));
        expect(
          tester.getRect(find.byType(AnimatedContainer)).size,
          equals(const Size(156, 186)),
        );
      },
    );
  });
}
