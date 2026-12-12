import 'package:flutter_test/flutter_test.dart';
import 'package:stomp_dart_client/stomp_frame.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/ICacheService.dart';
import 'package:love_in_chat/service/IHttpClient.dart';
import 'package:love_in_chat/service/IStompService.dart';
import 'package:http/http.dart' as http;

class FakeStompService implements IStompService {
  bool connected = false;
  @override
  bool get isConnected => connected;

  @override
  void addOnConnectListener(void Function() listener) {}

  @override
  void connect(
    AuthProvider authProvider, {
    void Function(MessageResponse message)? onMessageReceived,
    void Function(Map<String, dynamic> typingData)? onTypingReceived,
  }) {
    connected = true;
  }

  @override
  void disconnect() {
    connected = false;
  }

  @override
  void removeOnConnectListener(void Function() listener) {}

  @override
  void sendLiveLocationUpdate(
    String conversationId, {
    required String sessionId,
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
  }) {}

  @override
  void sendSignal(String userId, Map<String, dynamic> payload) {}

  @override
  void sendTypingEvent(String conversationId, {bool isTyping = true}) {}

  @override
  void subscribeToGroupCallTopic(
    String conversationId,
    void Function(StompFrame frame) callback,
  ) {}

  @override
  void subscribeToLiveLocation(
    String conversationId,
    void Function(Map<String, dynamic> raw) callback,
  ) {}

  @override
  void subscribeToReadReceipts(
    String conversationId,
    void Function(Map<String, dynamic> data) callback,
  ) {}

  @override
  void subscribeToSignaling(void Function(StompFrame frame) callback) {}

  @override
  void unsubscribeFromSignaling(void Function(StompFrame frame) callback) {}

  @override
  void subscribeToConversation(
    String conversationId,
    void Function(MessageResponse message) onMessage,
  ) {}

  @override
  void subscribeToTyping(
    String conversationId,
    void Function(Map<String, dynamic> typingData) onTyping,
  ) {}

  @override
  void subscribeToReactions(
    String conversationId,
    void Function(Map<String, dynamic> reactionData) onReaction,
  ) {}
}

class FakeCacheService implements ICacheService {
  final Map<String, List<ConversationResponse>> convs = {};
  final Map<String, List<MessageResponse>> msgs = {};

  @override
  Future<void> clearUser(String userId) async {
    convs.remove(userId);
  }

  @override
  Future<List<ConversationResponse>?> loadConversations(String userId) async {
    return convs[userId];
  }

  @override
  Future<List<MessageResponse>?> loadMessages(
    String userId,
    String conversationId,
  ) async {
    return msgs['${userId}_$conversationId'];
  }

  @override
  Future<void> saveConversations(
    String userId,
    List<ConversationResponse> conversations,
  ) async {
    convs[userId] = conversations;
  }

  @override
  Future<void> saveMessages(
    String userId,
    String conversationId,
    List<MessageResponse> messages,
  ) async {
    msgs['${userId}_$conversationId'] = messages;
  }
}

class FakeHttpClient implements IHttpClient {
  @override
  Future<http.Response> delete(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    return http.Response('{}', 200);
  }

  @override
  Future<http.Response> get(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    return http.Response('[]', 200);
  }

  @override
  Future<http.Response> patch(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  }) async {
    return http.Response('{}', 200);
  }

  @override
  Future<http.Response> post(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  }) async {
    return http.Response('{}', 200);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Dependency Inversion tests for ConversationProvider', () {
    test('ConversationProvider accepts custom injected dependencies', () {
      final fakeStomp = FakeStompService();
      final fakeCache = FakeCacheService();
      final fakeHttp = FakeHttpClient();

      final provider = ConversationProvider(
        stompService: fakeStomp,
        cacheService: fakeCache,
        httpClient: fakeHttp,
      );

      expect(provider, isNotNull);
      expect(fakeStomp.isConnected, isFalse);
    });
  });
}
