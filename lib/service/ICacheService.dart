import '../model/Response/ConversationResponse.dart';
import '../model/Response/MessageResponse.dart';
import 'CacheService.dart';

abstract class ICacheService {
  Future<void> saveConversations(
    String userId,
    List<ConversationResponse> conversations,
  );

  Future<List<ConversationResponse>?> loadConversations(String userId);

  Future<void> saveMessages(
    String userId,
    String conversationId,
    List<MessageResponse> messages,
  );

  Future<List<MessageResponse>?> loadMessages(
    String userId,
    String conversationId,
  );

  Future<void> clearUser(String userId);
}

class DefaultCacheService implements ICacheService {
  const DefaultCacheService();

  @override
  Future<void> saveConversations(
    String userId,
    List<ConversationResponse> conversations,
  ) =>
      CacheService.saveConversations(userId, conversations);

  @override
  Future<List<ConversationResponse>?> loadConversations(String userId) async {
    final cached = await CacheService.loadConversations(userId);
    return cached?.items;
  }

  @override
  Future<void> saveMessages(
    String userId,
    String conversationId,
    List<MessageResponse> messages,
  ) =>
      CacheService.saveMessages(userId, conversationId, messages);

  @override
  Future<List<MessageResponse>?> loadMessages(
    String userId,
    String conversationId,
  ) async {
    final cached = await CacheService.loadMessages(userId, conversationId);
    return cached?.items;
  }

  @override
  Future<void> clearUser(String userId) => CacheService.clearUser(userId);
}
