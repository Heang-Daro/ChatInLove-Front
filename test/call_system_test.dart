import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/CallSessionState.dart';
import 'package:love_in_chat/service/CallRegistry.dart';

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
}
