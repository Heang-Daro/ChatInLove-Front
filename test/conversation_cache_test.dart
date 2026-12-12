import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConversationCache & ConversationProvider merge tests', () {
    test('debugMergeMessages merges server messages and preserves decrypted content', () {
      final provider = ConversationProvider();
      final now = DateTime.now();

      final cachedMsg = MessageResponse(
        id: 'msg-1',
        conversationId: 'conv-1',
        senderId: 'user-a',
        senderUsername: 'User A',
        type: MessageType.TEXT,
        content: 'enc-data',
        decryptedContent: 'Hello world',
        isRead: true,
        createdAt: now,
      );

      final serverMsg = MessageResponse(
        id: 'msg-1',
        conversationId: 'conv-1',
        senderId: 'user-a',
        senderUsername: 'User A',
        type: MessageType.TEXT,
        content: 'enc-data',
        decryptedContent: null,
        isRead: true,
        createdAt: now,
      );

      final merged = provider.debugMergeMessages([cachedMsg], [serverMsg]);
      expect(merged.length, equals(1));
      expect(merged.first.decryptedContent, equals('Hello world'));
    });
  });
}
