import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/Response/ConversationResponse.dart';
import '../model/Response/MessageResponse.dart';
import '../provider/AuthProvider.dart';
import '../service/CacheService.dart';
import '../service/ICacheService.dart';

class ConversationCache extends ChangeNotifier {
  final ICacheService _cacheService;
  Timer? _conversationCacheTimer;
  Timer? _messageCacheTimer;
  int _sessionEpoch = 0;

  ConversationCache({ICacheService? cacheService})
      : _cacheService = cacheService ?? const DefaultCacheService();

  int get sessionEpoch => _sessionEpoch;

  DateTime activityTime(ConversationResponse c) =>
      c.lastMessageAt ?? c.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  DateTime messageTime(MessageResponse m) =>
      m.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  List<ConversationResponse> mergeConversations(
    List<ConversationResponse> cached,
    List<ConversationResponse> server,
  ) {
    final serverIds = server.map((c) => c.id).toSet();

    final byId = <String, ConversationResponse>{
      for (final c in cached) c.id: c,
    };
    for (final s in server) {
      byId[s.id] = s;
    }

    final merged = byId.values.toList()
      ..sort((a, b) => activityTime(b).compareTo(activityTime(a)));

    final cutoff = DateTime.now().subtract(CacheService.cacheTtl);
    return merged
        .where(
          (c) => serverIds.contains(c.id) || activityTime(c).isAfter(cutoff),
        )
        .toList();
  }

  List<MessageResponse> mergeMessages(
    List<MessageResponse> cached,
    List<MessageResponse> server,
  ) {
    final serverIds = server.map((m) => m.id).toSet();

    final byId = <String, MessageResponse>{for (final m in cached) m.id: m};
    for (final s in server) {
      final existing = byId[s.id];
      if (existing != null &&
          s.decryptedContent == null &&
          existing.decryptedContent != null &&
          existing.content == s.content) {
        byId[s.id] = s.copyWith(decryptedContent: existing.decryptedContent);
      } else {
        byId[s.id] = s;
      }
    }

    final merged = byId.values.toList()
      ..sort((a, b) => messageTime(b).compareTo(messageTime(a)));

    final cutoff = DateTime.now().subtract(CacheService.cacheTtl);
    return merged
        .where(
          (m) => serverIds.contains(m.id) || messageTime(m).isAfter(cutoff),
        )
        .toList();
  }

  void scheduleConversationCacheSave(
    AuthProvider authProvider,
    List<ConversationResponse> conversations,
    String? Function(AuthProvider) validCacheUserId,
  ) {
    final userId = validCacheUserId(authProvider);
    if (userId == null) return;
    final epoch = _sessionEpoch;
    _conversationCacheTimer?.cancel();
    _conversationCacheTimer = Timer(const Duration(milliseconds: 400), () {
      if (epoch != _sessionEpoch || validCacheUserId(authProvider) != userId) {
        return;
      }
      _cacheService.saveConversations(userId, List.of(conversations));
    });
  }

  void scheduleMessageCacheSave(
    AuthProvider authProvider,
    String conversationId,
    List<MessageResponse> currentMessages,
    String? Function(AuthProvider) validCacheUserId,
    String? activeConversationId,
  ) {
    final userId = validCacheUserId(authProvider);
    if (userId == null) return;
    final epoch = _sessionEpoch;
    _messageCacheTimer?.cancel();
    _messageCacheTimer = Timer(const Duration(milliseconds: 400), () {
      if (epoch != _sessionEpoch ||
          validCacheUserId(authProvider) != userId ||
          activeConversationId != conversationId) {
        return;
      }
      _cacheService.saveMessages(
        userId,
        conversationId,
        currentMessages
            .where((m) => m.sendStatus == MessageSendStatus.sent)
            .toList(),
      );
    });
  }

  void cancelTimers() {
    _conversationCacheTimer?.cancel();
    _messageCacheTimer?.cancel();
    _conversationCacheTimer = null;
    _messageCacheTimer = null;
  }

  void reset() {
    _sessionEpoch++;
    cancelTimers();
    notifyListeners();
  }
}
