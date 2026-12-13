import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationStatus.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';

/// Immutable resolved permissions for a conversation, combining backend
/// `conversation.permissions`, conversation `status`, and group member roles.
class EffectiveConversationPermissions {
  final bool canSendMessages;
  final bool canSendFiles;
  final bool canSendVoice;
  final bool canStartCalls;
  final bool isBotConversation;
  final bool isOfficial;
  final String? disabledMessage;
  final String? callBlockedMessage;

  const EffectiveConversationPermissions({
    this.canSendMessages = true,
    this.canSendFiles = true,
    this.canSendVoice = true,
    this.canStartCalls = true,
    this.isBotConversation = false,
    this.isOfficial = false,
    this.disabledMessage,
    this.callBlockedMessage,
  });
}

/// Single-responsibility policy that resolves effective UI permissions for any
/// conversation or target user across Chat, Header, Detail, and Profile screens.
class ConversationPermissionPolicy {
  const ConversationPermissionPolicy._();

  static EffectiveConversationPermissions resolve(
    ConversationResponse? conv, {
    required String currentUserId,
  }) {
    if (conv == null) {
      return const EffectiveConversationPermissions();
    }

    final perms = conv.permissions;
    final isGroup = conv.type == ConversationType.GROUP;
    final uid = currentUserId.trim();
    final me = isGroup
        ? conv.members
            .where((m) => m.userId == uid && m.leftAt == null)
            .firstOrNull
        : null;

    final isRejected = conv.status == ConversationStatus.REJECTED;
    final isPending = conv.status == ConversationStatus.PENDING;

    final canSendMessages = !isRejected &&
        perms.canSendMessages &&
        (!isGroup || (me?.permissions.canSendMessages ?? true));

    final canSendFiles = canSendMessages &&
        perms.canSendFiles &&
        (!isGroup || (me?.permissions.canSendMedia ?? true));

    final canSendVoice = canSendMessages &&
        perms.canSendVoice &&
        (!isGroup || (me?.permissions.canSendMedia ?? true));

    final canStartCalls = !isPending &&
        !isRejected &&
        perms.canStartCalls &&
        (!isGroup || (me?.permissions.canStartCalls ?? true));

    final isOfficial = perms.isOfficial ||
        conv.members.any(
          (m) => m.username.trim().toLowerCase() == 'in_love' ||
              m.username.trim().toLowerCase() == 'in love',
        );

    String? disabledMessage;
    if (!canSendMessages) {
      if (isPending) {
        disabledMessage = 'Accept the chat request to send messages.';
      } else if (isOfficial) {
        disabledMessage = 'Official In Love notifications — replies are disabled.';
      } else {
        disabledMessage = 'You do not have permission to send messages.';
      }
    }

    String? callBlockedMessage;
    if (!canStartCalls) {
      if (isPending || isRejected) {
        callBlockedMessage =
            'You cannot call until the chat request is accepted.';
      } else if (perms.isBotConversation) {
        callBlockedMessage = 'This bot does not support voice or video calls.';
      } else {
        callBlockedMessage =
            'You do not have permission to start a call in this conversation.';
      }
    }

    return EffectiveConversationPermissions(
      canSendMessages: canSendMessages,
      canSendFiles: canSendFiles,
      canSendVoice: canSendVoice,
      canStartCalls: canStartCalls,
      isBotConversation: perms.isBotConversation,
      isOfficial: isOfficial,
      disabledMessage: disabledMessage,
      callBlockedMessage: callBlockedMessage,
    );
  }

  /// Finds an existing private conversation with [targetUserId] across active
  /// conversations and pending requests.
  static ConversationResponse? findPrivateWithUser(
    ConversationProvider convos,
    String targetUserId,
  ) {
    final target = targetUserId.trim();
    if (target.isEmpty) return null;
    for (final c in convos.conversations) {
      if (c.type == ConversationType.PRIVATE &&
          c.members.any((m) => m.userId == target)) {
        return c;
      }
    }
    for (final c in convos.incomingRequests) {
      if (c.type == ConversationType.PRIVATE &&
          c.members.any((m) => m.userId == target)) {
        return c;
      }
    }
    return null;
  }

  /// Returns true if the current user can start a call with [user] from their
  /// profile (requires an accepted conversation with `canStartCalls == true`).
  static bool canCallUser(
    ConversationProvider convos, {
    required UserResponse user,
    required String currentUserId,
  }) {
    final conv = findPrivateWithUser(convos, user.id);
    if (conv == null) return false;
    return resolve(conv, currentUserId: currentUserId).canStartCalls;
  }
}
