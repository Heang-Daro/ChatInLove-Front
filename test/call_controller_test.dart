import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CallController & ConversationProvider call handling tests', () {
    test('initial call state is clear', () {
      final provider = ConversationProvider();
      expect(provider.activeGroupCalls, isEmpty);
      expect(provider.activeCallOnAnotherDevice, isFalse);
    });

    test('handleGroupCallSignal GROUP_CALL_STARTED creates active group call info', () {
      final provider = ConversationProvider();
      provider.handleGroupCallSignal({
        'type': 'GROUP_CALL_STARTED',
        'callSessionId': 'session-101',
        'conversationId': 'conv-1',
        'callerUserId': 'user-a',
        'activeParticipants': ['user-a'],
        'callType': 'AUDIO',
      });

      expect(provider.activeGroupCalls.containsKey('session-101'), isTrue);
      final info = provider.activeGroupCalls['session-101']!;
      expect(info.callSessionId, equals('session-101'));
      expect(info.conversationId, equals('conv-1'));
      expect(info.callerUserId, equals('user-a'));
      expect(info.participantCount, equals(1));
      expect(info.isVideo, isFalse);
    });

    test('handleGroupCallSignal JOIN_CALL updates participant count', () {
      final provider = ConversationProvider();
      provider.handleGroupCallSignal({
        'type': 'GROUP_CALL_STARTED',
        'callSessionId': 'session-101',
        'conversationId': 'conv-1',
        'callerUserId': 'user-a',
        'activeParticipants': ['user-a'],
      });

      provider.handleGroupCallSignal({
        'type': 'JOIN_CALL',
        'callSessionId': 'session-101',
        'conversationId': 'conv-1',
        'activeParticipants': ['user-a', 'user-b'],
      });

      expect(provider.activeGroupCalls['session-101']!.participantCount, equals(2));
    });

    test('handleGroupCallSignal CALL_ENDED removes group call and resets call state', () {
      final provider = ConversationProvider();
      provider.handleGroupCallSignal({
        'type': 'GROUP_CALL_STARTED',
        'callSessionId': 'session-101',
        'conversationId': 'conv-1',
        'callerUserId': 'user-a',
        'activeParticipants': ['user-a'],
      });

      provider.handleGroupCallSignal({
        'type': 'CALL_ENDED',
        'callSessionId': 'session-101',
        'conversationId': 'conv-1',
      });

      expect(provider.activeGroupCalls.containsKey('session-101'), isFalse);
    });

    test('markCallEnded resets activeCallOnAnotherDevice', () {
      final provider = ConversationProvider();
      provider.markCallEnded();
      expect(provider.activeCallOnAnotherDevice, isFalse);
    });
  });
}
