import '../emun/MessageType.dart';
import '../../api/api.dart';
import '../../service/EncryptedMediaService.dart';
import '../../service/ProfileShareService.dart';
import '../../util/DateTimeHelper.dart';

enum MessageSendStatus { sent, sending, failed }

class BotButton {
  final String text;
  final String callbackData;

  const BotButton({
    required this.text,
    required this.callbackData,
  });

  factory BotButton.fromJson(Map<String, dynamic> json) {
    return BotButton(
      text: json['text']?.toString() ?? '',
      callbackData: json['callbackData']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'callbackData': callbackData,
      };
}

class MessageMetadata {
  final List<List<BotButton>>? buttons;
  final String? callbackData;
  final String? mediaObjectId;
  final String? excludeDeviceSessionId;
  final String? fileUrl;
  final String? caption;
  final String? fileName;
  final String? mimeType;
  final num? fileSize;

  const MessageMetadata({
    this.buttons,
    this.callbackData,
    this.mediaObjectId,
    this.excludeDeviceSessionId,
    this.fileUrl,
    this.caption,
    this.fileName,
    this.mimeType,
    this.fileSize,
  });

  factory MessageMetadata.fromJson(Map<String, dynamic> json) {
    List<List<BotButton>>? parsedButtons;
    final rawButtons = json['buttons'];
    if (rawButtons is List) {
      parsedButtons = rawButtons
          .whereType<List>()
          .map(
            (row) => row
                .whereType<Map>()
                .map(
                  (btn) => BotButton.fromJson(
                    btn.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                )
                .where((b) => b.text.isNotEmpty)
                .toList(),
          )
          .where((row) => row.isNotEmpty)
          .toList();
    }
    return MessageMetadata(
      buttons: parsedButtons,
      callbackData: json['callbackData']?.toString(),
      mediaObjectId: json['mediaObjectId']?.toString(),
      excludeDeviceSessionId: json['excludeDeviceSessionId']?.toString(),
      fileUrl: json['fileUrl']?.toString(),
      caption: json['caption']?.toString(),
      fileName: json['fileName']?.toString(),
      mimeType: json['mimeType']?.toString(),
      fileSize: json['fileSize'] is num
          ? json['fileSize'] as num
          : num.tryParse(json['fileSize']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
        if (buttons != null)
          'buttons': buttons!
              .map((row) => row.map((b) => b.toJson()).toList())
              .toList(),
        if (callbackData != null) 'callbackData': callbackData,
        if (mediaObjectId != null && mediaObjectId!.isNotEmpty)
          'mediaObjectId': mediaObjectId,
        if (excludeDeviceSessionId != null &&
            excludeDeviceSessionId!.isNotEmpty)
          'excludeDeviceSessionId': excludeDeviceSessionId,
        if (fileUrl != null && fileUrl!.isNotEmpty) 'fileUrl': fileUrl,
        if (caption != null && caption!.isNotEmpty) 'caption': caption,
        if (fileName != null && fileName!.isNotEmpty) 'fileName': fileName,
        if (mimeType != null && mimeType!.isNotEmpty) 'mimeType': mimeType,
        if (fileSize != null) 'fileSize': fileSize,
      };
}

class MessageReactionResponse {
  final String emoji;
  final String userId;
  final String username;

  const MessageReactionResponse({
    required this.emoji,
    required this.userId,
    required this.username,
  });

  factory MessageReactionResponse.fromJson(Map<String, dynamic> json) {
    return MessageReactionResponse(
      emoji: json['emoji']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'emoji': emoji,
        'userId': userId,
        'username': username,
      };
}

class ReplyToMessageSummary {
  final String id;
  final String senderId;
  final String senderUsername;
  final MessageType type;
  final String content;
  final bool isEncrypted;

  const ReplyToMessageSummary({
    required this.id,
    required this.senderId,
    required this.senderUsername,
    required this.type,
    required this.content,
    this.isEncrypted = false,
  });

  factory ReplyToMessageSummary.fromJson(Map<String, dynamic> json) {
    MessageType parsedType = MessageType.TEXT;
    if (json['type'] is String) {
      final typeStr = (json['type'] as String).toLowerCase();
      parsedType = MessageType.values.firstWhere(
        (e) => e.name.toLowerCase() == typeStr,
        orElse: () => MessageType.TEXT,
      );
    }
    return ReplyToMessageSummary(
      id: json['id']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      senderUsername: json['senderUsername']?.toString() ?? '',
      type: parsedType,
      content: json['content']?.toString() ?? '',
      isEncrypted: json['isEncrypted'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderId': senderId,
        'senderUsername': senderUsername,
        'type': type.name,
        'content': content,
        'isEncrypted': isEncrypted,
      };
}

class MessageResponse {
  final String id;
  final String conversationId;
  final String senderId;
  final String senderUsername;
  final MessageType type;
  final String content;
  final bool isRead;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final DateTime? deletedAt;
  final String? relatedCallId;
  final bool isEncrypted;
  final String? encryptionAlgorithm;
  final int? senderKeyVersion;
  final String? encryptionIv;

  /// Runtime-decrypted plaintext for [isEncrypted] messages (never persisted
  /// to network JSON or ciphertext caches).
  final String? decryptedContent;

  /// Monotonic server-side cursor. Sent back to the server as `?after=<id>`
  /// to fetch only the messages that were missed while offline.
  final int? sequenceId;

  /// Local delivery state for optimistic outgoing messages (never persisted).
  final MessageSendStatus sendStatus;
  final String? sendError;
  final String? clientKey;
  final MessageMetadata? metadata;
  final List<MessageReactionResponse>? reactions;
  final ReplyToMessageSummary? replyToMessage;
  final List<String> mentionedUserIds;

  bool get isSending => sendStatus == MessageSendStatus.sending;
  bool get isFailed => sendStatus == MessageSendStatus.failed;
  String get stableKey => clientKey ?? id;

  MessageResponse({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderUsername,
    required this.type,
    required this.content,
    required this.isRead,
    this.createdAt,
    this.editedAt,
    this.deletedAt,
    this.relatedCallId,
    this.sequenceId,
    this.isEncrypted = false,
    this.encryptionAlgorithm,
    this.senderKeyVersion,
    this.encryptionIv,
    this.decryptedContent,
    this.sendStatus = MessageSendStatus.sent,
    this.sendError,
    this.clientKey,
    this.metadata,
    this.reactions,
    this.replyToMessage,
    this.mentionedUserIds = const [],
  });

  EncryptedMediaDescriptor? get encryptedMediaDescriptor {
    if (!isEncrypted ||
        (type != MessageType.IMAGE && type != MessageType.VIDEO)) {
      return null;
    }
    return EncryptedMediaDescriptor.tryParse(decryptedContent);
  }

  String get displayContent {
    if (!isEncrypted) return content;
    if (type == MessageType.IMAGE) return '📷 Encrypted photo';
    if (type == MessageType.VIDEO) return '🎥 Encrypted video';
    final plain = decryptedContent;
    if (plain != null) return plain;
    return '🔒 Encrypted message';
  }

  MessageResponse copyWith({
    String? id,
    String? conversationId,
    String? senderId,
    String? senderUsername,
    MessageType? type,
    String? content,
    bool? isRead,
    DateTime? createdAt,
    DateTime? editedAt,
    DateTime? deletedAt,
    String? relatedCallId,
    int? sequenceId,
    bool? isEncrypted,
    String? encryptionAlgorithm,
    int? senderKeyVersion,
    String? encryptionIv,
    String? decryptedContent,
    MessageSendStatus? sendStatus,
    String? sendError,
    String? clientKey,
    MessageMetadata? metadata,
    List<MessageReactionResponse>? reactions,
    ReplyToMessageSummary? replyToMessage,
    List<String>? mentionedUserIds,
    bool clearSendError = false,
  }) {
    return MessageResponse(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      senderUsername: senderUsername ?? this.senderUsername,
      type: type ?? this.type,
      content: content ?? this.content,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      relatedCallId: relatedCallId ?? this.relatedCallId,
      sequenceId: sequenceId ?? this.sequenceId,
      isEncrypted: isEncrypted ?? this.isEncrypted,
      encryptionAlgorithm: encryptionAlgorithm ?? this.encryptionAlgorithm,
      senderKeyVersion: senderKeyVersion ?? this.senderKeyVersion,
      encryptionIv: encryptionIv ?? this.encryptionIv,
      decryptedContent: decryptedContent ?? this.decryptedContent,
      sendStatus: sendStatus ?? this.sendStatus,
      sendError: clearSendError ? null : (sendError ?? this.sendError),
      clientKey: clientKey ?? this.clientKey,
      metadata: metadata ?? this.metadata,
      reactions: reactions ?? this.reactions,
      replyToMessage: replyToMessage ?? this.replyToMessage,
      mentionedUserIds: mentionedUserIds ?? this.mentionedUserIds,
    );
  }

  /// Strips inline markdown markers (`***bold italic***`, `**bold**`,
  /// `*italic*`, `~~strike~~`, `` `code` ``, ``` ```code``` ```) so system
  /// notifications and chat list previews show clean text.
  static String stripMarkdownForPreview(String raw) {
    var result = raw.replaceAllMapped(
      RegExp(r'```([\s\S]*?)```'),
      (m) => m[1]?.trim() ?? '',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'\*\*\*(.+?)\*\*\*|\*\*(.+?)\*\*|\*(.+?)\*|~~(.+?)~~|`(.+?)`',
        dotAll: true,
      ),
      (m) => m[1] ?? m[2] ?? m[3] ?? m[4] ?? m[5] ?? '',
    );
    return result.trim();
  }

  /// Human readable preview for chat lists / notifications.
  ///
  /// Media messages (image, voice, video, file) store a file path, never show
  /// that raw path or an `http://...` URL to the user.
  String get previewText {
    switch (type) {
      case MessageType.IMAGE:
        return "Image";
      case MessageType.VIDEO:
        return "Video";
      case MessageType.VOICE:
        return "Voice Note";
      case MessageType.FILE:
        final name = fileNameFromUrl(content);
        return name.isNotEmpty ? name : "Document";
      case MessageType.CALL:
        return "Call";
      case MessageType.LIVE_LOCATION:
        return "Live Location";
      case MessageType.SYSTEM:
      case MessageType.TEXT:
        final profilePreview = ProfileShareService.previewLabelForText(
          displayContent,
        );
        if (profilePreview != null) return profilePreview;
        final stripped = stripMarkdownForPreview(displayContent);
        return stripped.isNotEmpty ? stripped : displayContent;
    }
  }

  /// Absolute URL of the media, always rebuilt from the currently configured
  /// server address so changing the network/domain keeps old media working.
  String get mediaUrl {
    if (isEncrypted &&
        (type == MessageType.IMAGE || type == MessageType.VIDEO)) {
      final desc = encryptedMediaDescriptor;
      if (desc != null) return resolveFileUrl(desc.mediaUrl);
      return '';
    }
    return resolveFileUrl(content);
  }

  factory MessageResponse.fromJson(Map<String, dynamic> json) {
    // Safely parse String type into MessageType enum
    MessageType parsedType = MessageType.TEXT; // Default fallback
    if (json['type'] is String) {
      final typeStr = (json['type'] as String).toLowerCase();
      parsedType = MessageType.values.firstWhere(
        (e) => e.name.toLowerCase() == typeStr,
        orElse: () => MessageType.TEXT,
      );
    }

    List<MessageReactionResponse>? parsedReactions;
    if (json['reactions'] is List) {
      parsedReactions = (json['reactions'] as List)
          .whereType<Map>()
          .map((r) => MessageReactionResponse.fromJson(
                Map<String, dynamic>.from(r),
              ))
          .toList();
    }

    ReplyToMessageSummary? parsedReplyTo;
    if (json['replyToMessage'] is Map) {
      parsedReplyTo = ReplyToMessageSummary.fromJson(
        Map<String, dynamic>.from(json['replyToMessage'] as Map),
      );
    }

    return MessageResponse(
      id: json['id'] ?? '',
      conversationId: json['conversationId'] ?? '',
      senderId: json['senderId'] ?? '',
      senderUsername: json['senderUsername'] ?? '',
      type: parsedType,
      content: json['content'] ?? '',
      isRead: json['isRead'] ?? false,
      createdAt: DateTimeHelper.parseTimestamp(json['createdAt']),
      editedAt: DateTimeHelper.parseTimestamp(json['editedAt']),
      deletedAt: DateTimeHelper.parseTimestamp(json['deletedAt']),
      relatedCallId: json['relatedCallId'],
      sequenceId: json['sequenceId'] is num
          ? (json['sequenceId'] as num).toInt()
          : null,
      isEncrypted: json['isEncrypted'] == true,
      encryptionAlgorithm: json['encryptionAlgorithm']?.toString(),
      senderKeyVersion: json['senderKeyVersion'] is num
          ? (json['senderKeyVersion'] as num).toInt()
          : int.tryParse(json['senderKeyVersion']?.toString() ?? ''),
      encryptionIv: json['encryptionIv']?.toString(),
      metadata: json['metadata'] is Map
          ? MessageMetadata.fromJson(
              Map<String, dynamic>.from(json['metadata'] as Map),
            )
          : null,
      reactions: parsedReactions,
      replyToMessage: parsedReplyTo,
      mentionedUserIds: json['mentionedUserIds'] is List
          ? (json['mentionedUserIds'] as List)
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'conversationId': conversationId,
      'senderId': senderId,
      'senderUsername': senderUsername,
      'type': type.name, // Convert enum back to string format for serialization
      'content': content,
      'isRead': isRead,
      'createdAt': createdAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(createdAt!),
      'editedAt': editedAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(editedAt!),
      'deletedAt': deletedAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(deletedAt!),
      'relatedCallId': relatedCallId,
      'sequenceId': sequenceId,
      'isEncrypted': isEncrypted,
      if (encryptionAlgorithm != null)
        'encryptionAlgorithm': encryptionAlgorithm,
      if (senderKeyVersion != null) 'senderKeyVersion': senderKeyVersion,
      if (encryptionIv != null) 'encryptionIv': encryptionIv,
      if (metadata != null) 'metadata': metadata!.toJson(),
      if (reactions != null)
        'reactions': reactions!.map((r) => r.toJson()).toList(),
      if (replyToMessage != null) 'replyToMessage': replyToMessage!.toJson(),
      if (mentionedUserIds.isNotEmpty) 'mentionedUserIds': mentionedUserIds,
    };
  }
}
