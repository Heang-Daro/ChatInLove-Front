import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/data/database/app_database.dart';
import 'package:love_in_chat/data/database/chat_dao.dart';
import 'package:love_in_chat/data/database/message_dao.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/PresenceService.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAuthProvider extends ChangeNotifier implements AuthProvider {
  _StubAuthProvider([this._userId]);

  String? _userId;

  @override
  String? get currentUserId => _userId;

  void setUserId(String? next) {
    _userId = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PresenceService().clear();
    CallRegistry().clear();
  });

  test('ConversationProvider.syncAuthSession resets memory and singletons on logout and switch', () {
    final auth = _StubAuthProvider('user-a');
    final convos = ConversationProvider();

    convos.syncAuthSession(auth);
    convos.authProviderUserId = 'user-a';
    convos.conversations.add(
      ConversationResponse(
        id: 'conv-1',
        type: ConversationType.PRIVATE,
        members: const [],
      ),
    );
    convos.searchResults.add(
      const UserResponse(id: 'u1', username: 'alice', email: 'alice@example.com'),
    );
    convos.handleGroupCallSignal({
      'type': 'GROUP_CALL_STARTED',
      'callSessionId': 'sess-1',
      'conversationId': 'conv-1',
      'fromUserId': 'user-a',
      'activeParticipants': ['user-a'],
    });
    PresenceService().updateFromMap({'userId': 'u2', 'online': true});
    CallRegistry().registerOrMerge({
      'callSessionId': 'call-1',
      'conversationId': 'conv-1',
      'fromUserId': 'u2',
      'callerName': 'Bob',
    });

    // Switch directly to user-b -> all user-a caches & singletons are cleared.
    auth.setUserId('user-b');
    convos.syncAuthSession(auth);

    expect(convos.conversations, isEmpty);
    expect(convos.incomingRequests, isEmpty);
    expect(convos.currentMessages, isEmpty);
    expect(convos.searchResults, isEmpty);
    expect(convos.activeGroupCalls, isEmpty);
    expect(convos.authProviderUserId, isNull);
    expect(PresenceService().isOnline('u2'), isFalse);
    expect(CallRegistry().get('call-1'), isNull);

    // Re-populate for user-b then logout -> cleared again cleanly.
    PresenceService().updateFromMap({'userId': 'u3', 'online': true});
    auth.setUserId(null);
    convos.syncAuthSession(auth);

    expect(PresenceService().isOnline('u3'), isFalse);
  });

  test('ChatRepository.syncUserScope wipes SQLite rows on account switch and logout', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final auth = _StubAuthProvider('user-a');
    final repo = ChatRepository(db: db, auth: auth);

    await repo.syncUserScope('user-a');
    await ChatDao(db).upsertChat(
      id: 'chat-a',
      name: 'User A Chat',
      lastMessage: 'Secret A',
    );
    await MessageDao(db).insertOptimisticMessage(
      MessagesCompanion.insert(
        localId: 'msg-a',
        chatId: 'chat-a',
        senderId: 'user-a',
        content: 'Secret A',
        timestamp: DateTime(2026, 1, 1),
        status: DeliveryStatus.sent,
        messageType: MessageType.TEXT,
      ),
    );
    expect(await repo.watchChats().first, hasLength(1));
    expect(await repo.watchMessages('chat-a').first, hasLength(1));

    // Switch directly from user-a to user-b -> SQLite chats/messages wiped.
    auth.setUserId('user-b');
    await repo.syncUserScope('user-b');
    expect(await repo.watchChats().first, isEmpty);
    expect(await repo.watchMessages('chat-a').first, isEmpty);

    // Cold-start persistence check: user-b writes a row, another repo for user-c wipes it.
    await ChatDao(db).upsertChat(id: 'chat-b', name: 'User B Chat');
    expect(await repo.watchChats().first, hasLength(1));

    final authC = _StubAuthProvider('user-c');
    final repoC = ChatRepository(db: db, auth: authC);
    await repoC.syncUserScope('user-c');
    expect(await repoC.watchChats().first, isEmpty);
  });
}
