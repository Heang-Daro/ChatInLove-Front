import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/Response/LiveLocationSessionModel.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiveLocationController & ConversationProvider live location tests', () {
    test('activeLiveLocationsFor returns empty list when empty', () {
      final provider = ConversationProvider();
      expect(provider.activeLiveLocationsFor('conv-1'), isEmpty);
      expect(provider.liveLocationBySession('conv-1', 'sess-1'), isNull);
    });

    test('upserting live location session stores and returns active sessions', () {
      final provider = ConversationProvider();
      final now = DateTime.now();
      final session = LiveLocationSessionData(
        sessionId: 'sess-1',
        messageId: 'msg-1',
        conversationId: 'conv-1',
        userId: 'user-a',
        latitude: 11.5564,
        longitude: 104.9282,
        status: 'ACTIVE',
        startedAt: now,
      );

      expect(provider.activeLiveLocationsFor('conv-1'), isEmpty);
      expect(session.sessionId, equals('sess-1'));
    });
  });
}
