import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_frame.dart';
import '../model/Response/MessageResponse.dart';
import '../provider/AuthProvider.dart';

abstract class IStompService {
  bool get isConnected;
  void connect(
    AuthProvider authProvider, {
    Function(MessageResponse message)? onMessageReceived,
    Function(Map<String, dynamic> typingData)? onTypingReceived,
  });
  void disconnect();
  void sendSignal(String userId, Map<String, dynamic> payload);
  void subscribeToSignaling(Function(StompFrame frame) callback);
  void unsubscribeFromSignaling(Function(StompFrame frame) callback);
  void addOnConnectListener(VoidCallback listener);
  void removeOnConnectListener(VoidCallback listener);
  void subscribeToGroupCallTopic(
    String conversationId,
    Function(StompFrame frame) callback,
  );
  void sendTypingEvent(String conversationId, {bool isTyping = true});
  void subscribeToLiveLocation(
    String conversationId,
    Function(Map<String, dynamic> raw) callback,
  );
  void sendLiveLocationUpdate(
    String conversationId, {
    required String sessionId,
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
  });
  void subscribeToReadReceipts(
    String conversationId,
    Function(Map<String, dynamic> data) callback,
  );
  void subscribeToConversation(
    String conversationId,
    Function(MessageResponse message) onMessage,
  );
  void subscribeToTyping(
    String conversationId,
    Function(Map<String, dynamic> typingData) onTyping,
  );
  void subscribeToReactions(
    String conversationId,
    Function(Map<String, dynamic> reactionData) onReaction,
  );
}
