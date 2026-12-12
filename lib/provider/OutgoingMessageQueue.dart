import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../model/Response/MessageResponse.dart';
import '../model/emun/MessageType.dart';
import '../provider/AuthProvider.dart';

class PendingOutgoingPayload {
  final String tempId;
  final String conversationId;
  final String content;
  final MessageType type;
  final List<int>? bytes;
  final String? fileName;
  final File? file;
  final MessageType? overrideType;
  final String? callbackData;
  final MessageMetadata? metadata;
  final bool forceE2eeEncrypt;
  String? decryptedContentOverride;
  MessageResponse snapshot;

  PendingOutgoingPayload({
    required this.tempId,
    required this.conversationId,
    required this.content,
    required this.type,
    required this.snapshot,
    this.bytes,
    this.fileName,
    this.file,
    this.overrideType,
    this.callbackData,
    this.metadata,
    this.forceE2eeEncrypt = false,
  });
}

class OutgoingMessageQueue extends ChangeNotifier {
  final Map<String, PendingOutgoingPayload> _pendingPayloads = {};
  int _sessionEpoch = 0;

  int get sessionEpoch => _sessionEpoch;

  PendingOutgoingPayload? getPending(String tempId) => _pendingPayloads[tempId];

  bool containsPending(String tempId) => _pendingPayloads.containsKey(tempId);

  void setDecryptedContentOverride(String tempId, String content) {
    _pendingPayloads[tempId]?.decryptedContentOverride = content;
  }

  void remove(String tempId) {
    _pendingPayloads.remove(tempId);
  }

  void reattachPendingForConversation(
    String conversationId,
    List<MessageResponse> currentMessages,
    DateTime Function(MessageResponse) messageTime,
  ) {
    final pendingForChat = _pendingPayloads.values
        .where((p) => p.conversationId == conversationId)
        .toList();
    if (pendingForChat.isEmpty) return;

    for (final p in pendingForChat) {
      if (!currentMessages.any((m) => m.id == p.tempId)) {
        currentMessages.insert(0, p.snapshot);
      }
    }
    currentMessages.sort((a, b) => messageTime(b).compareTo(messageTime(a)));
  }

  String ensureOptimisticMessage({
    required AuthProvider authProvider,
    required String conversationId,
    required String content,
    required MessageType type,
    required List<MessageResponse> currentMessages,
    required String? activeConversationId,
    String? authProviderUserId,
    String? existingTempId,
    List<int>? bytes,
    String? fileName,
    File? file,
    MessageType? overrideType,
    String? callbackData,
    MessageMetadata? metadata,
    bool forceE2eeEncrypt = false,
  }) {
    final tempId = existingTempId ?? 'local_${const Uuid().v4()}';
    final myId =
        authProvider.currentUserId?.trim() ?? authProviderUserId ?? '';
    final myName = authProvider.currentUser?.username ?? '';

    final existingIdx = currentMessages.indexWhere((m) => m.id == tempId);
    final optimistic = existingIdx != -1
        ? currentMessages[existingIdx].copyWith(
            sendStatus: MessageSendStatus.sending,
            clearSendError: true,
          )
        : MessageResponse(
            id: tempId,
            conversationId: conversationId,
            senderId: myId,
            senderUsername: myName,
            type: type,
            content: content,
            isRead: false,
            createdAt: DateTime.now(),
            sendStatus: MessageSendStatus.sending,
            clientKey: tempId,
          );

    if (existingIdx != -1) {
      currentMessages[existingIdx] = optimistic;
    } else if (activeConversationId == conversationId) {
      currentMessages.insert(0, optimistic);
    }

    final existingPayload = _pendingPayloads[tempId];
    _pendingPayloads[tempId] = PendingOutgoingPayload(
      tempId: tempId,
      conversationId: conversationId,
      content: existingPayload?.content ?? content,
      type: existingPayload?.type ?? type,
      bytes: existingPayload?.bytes ?? bytes,
      fileName: existingPayload?.fileName ?? fileName,
      file: existingPayload?.file ?? file,
      overrideType: existingPayload?.overrideType ?? overrideType,
      callbackData: existingPayload?.callbackData ?? callbackData,
      metadata: existingPayload?.metadata ?? metadata,
      forceE2eeEncrypt:
          (existingPayload?.forceE2eeEncrypt ?? false) || forceE2eeEncrypt,
      snapshot: optimistic,
    );

    notifyListeners();
    return tempId;
  }

  void markOptimisticFailed(
    String tempId,
    String errorMsg,
    List<MessageResponse> currentMessages,
  ) {
    final idx = currentMessages.indexWhere((m) => m.id == tempId);
    if (idx != -1) {
      final failedMsg = currentMessages[idx].copyWith(
        sendStatus: MessageSendStatus.failed,
        sendError: errorMsg,
      );
      currentMessages[idx] = failedMsg;
      final pending = _pendingPayloads[tempId];
      if (pending != null) {
        pending.snapshot = failedMsg;
      }
    } else {
      final pending = _pendingPayloads[tempId];
      if (pending != null) {
        pending.snapshot = pending.snapshot.copyWith(
          sendStatus: MessageSendStatus.failed,
          sendError: errorMsg,
        );
      }
    }
    notifyListeners();
  }

  void removeFailedMessage(
    String messageId,
    List<MessageResponse> currentMessages,
  ) {
    _pendingPayloads.remove(messageId);
    currentMessages.removeWhere((m) => m.id == messageId);
    notifyListeners();
  }

  Future<bool> retrySendMessage({
    required AuthProvider authProvider,
    required String messageId,
    required Future<bool> Function(
      AuthProvider authProvider,
      String conversationId,
      File file, {
      required MessageType mediaType,
      void Function(double progress)? onProgress,
      String? existingTempId,
    }) uploadAndSendEncryptedMedia,
    required Future<bool> Function(
      AuthProvider authProvider,
      String conversationId,
      File file, {
      MessageType? overrideType,
      void Function(double)? onProgress,
      String? existingTempId,
    }) uploadResumableMedia,
    required Future<bool> Function(
      AuthProvider authProvider,
      String conversationId,
      Uint8List bytes,
      String fileName, {
      required MessageType mediaType,
      String? existingTempId,
    }) uploadAndSendEncryptedMediaBytes,
    required Future<bool> Function(
      AuthProvider authProvider,
      String conversationId,
      List<int> bytes,
      String fileName, {
      MessageType? overrideType,
      String? existingTempId,
    }) uploadAndSendMessage,
    required Future<bool> Function(
      AuthProvider authProvider,
      String conversationId,
      String content, {
      MessageType type,
      String? existingTempId,
      String? callbackData,
      MessageMetadata? metadata,
      bool forceE2eeEncrypt,
    }) sendMessage,
  }) async {
    final pending = _pendingPayloads[messageId];
    if (pending == null) return false;

    if (pending.file != null) {
      final mediaType = pending.overrideType ?? pending.type;
      if (mediaType == MessageType.IMAGE || mediaType == MessageType.VIDEO) {
        return await uploadAndSendEncryptedMedia(
          authProvider,
          pending.conversationId,
          pending.file!,
          mediaType: mediaType,
          existingTempId: messageId,
        );
      }
      return await uploadResumableMedia(
        authProvider,
        pending.conversationId,
        pending.file!,
        overrideType: pending.overrideType,
        existingTempId: messageId,
      );
    }

    if (pending.bytes != null && pending.fileName != null) {
      final mediaType = pending.overrideType ?? pending.type;
      if (mediaType == MessageType.IMAGE || mediaType == MessageType.VIDEO) {
        return await uploadAndSendEncryptedMediaBytes(
          authProvider,
          pending.conversationId,
          Uint8List.fromList(pending.bytes!),
          pending.fileName!,
          mediaType: mediaType,
          existingTempId: messageId,
        );
      }
      return await uploadAndSendMessage(
        authProvider,
        pending.conversationId,
        pending.bytes!,
        pending.fileName!,
        overrideType: pending.overrideType,
        existingTempId: messageId,
      );
    }

    return await sendMessage(
      authProvider,
      pending.conversationId,
      pending.content,
      type: pending.type,
      existingTempId: messageId,
      callbackData: pending.callbackData,
      metadata: pending.metadata,
      forceE2eeEncrypt: pending.forceE2eeEncrypt,
    );
  }

  void reset() {
    _sessionEpoch++;
    _pendingPayloads.clear();
    notifyListeners();
  }
}
