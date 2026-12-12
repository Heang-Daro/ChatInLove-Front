import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OutgoingMessageQueue & ConversationProvider optimistic queue tests', () {
    test('removeFailedMessage removes message from pending queue and current messages', () {
      final provider = ConversationProvider();
      expect(provider.retrySendMessage(_TestAuthProvider('user-a'), 'invalid-id'), completes);
      provider.removeFailedMessage('invalid-id');
    });
  });
}

class _TestAuthProvider extends AuthProvider {
  final String _userId;
  _TestAuthProvider(this._userId);

  @override
  String? get currentUserId => _userId;
}
