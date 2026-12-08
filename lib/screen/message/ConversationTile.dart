import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import '../../service/CallOverlayController.dart';
import '../../service/PresenceService.dart';
import 'GroupCallMessageCard.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/BotBadge.dart';
import '../../util/DateTimeHelper.dart';
import '../ConversationPage.dart';
import 'message_shortcuts.dart';

class ConversationTile extends StatelessWidget {
  final ConversationResponse chat;
  final String currentUserId; // required: used to find the OTHER member

  const ConversationTile({
    super.key,
    required this.chat,
    required this.currentUserId,
  });

  String _callLabel(BuildContext context, String content) {
    final parts = content.split(':');
    final kind = parts.isNotEmpty ? parts[0].toUpperCase() : 'AUDIO';
    if (kind == 'GROUP_CALL') {
      final sessionId = parts.length > 1 ? parts[1] : '';
      final callType = parts.length > 2 ? parts[2].toUpperCase() : 'AUDIO';
      final isVideo = callType == 'VIDEO';
      bool isActive = false;
      try {
        isActive = context
            .select<ConversationProvider, bool>(
              (p) =>
                  p.activeGroupCalls.containsKey(sessionId) ||
                  p.activeGroupCalls.values
                      .any((c) => c.conversationId == chat.id),
            );
      } catch (_) {}
      final base = isVideo ? 'Group video call' : 'Group voice call';
      return isActive ? '$base · Ongoing' : base;
    }

    final rest = parts.length > 1 ? parts.sublist(1).join(':') : '';
    final isVideo = kind == 'VIDEO';
    switch (rest) {
      case 'MISSED':
        return isVideo ? 'Missed video call' : 'Missed call';
      case 'REJECTED':
        return isVideo ? 'Declined video call' : 'Declined call';
      case 'CANCELLED':
        return isVideo ? 'Cancelled video call' : 'Cancelled call';
      default:
        return isVideo ? 'Video call · $rest' : 'Voice call · $rest';
    }
  }

  IconData _callIcon(String content) {
    final parts = content.split(':');
    if (parts.isNotEmpty && parts[0].toUpperCase() == 'GROUP_CALL') {
      final isVideo = parts.length > 2 && parts[2].toUpperCase() == 'VIDEO';
      return isVideo ? Icons.videocam_rounded : Icons.call_rounded;
    }
    final rest = content.contains(':')
        ? content.split(':').sublist(1).join(':')
        : '';
    final isVideo = content.toUpperCase().startsWith('VIDEO');
    if (rest == 'MISSED' || rest == 'REJECTED' || rest == 'CANCELLED') {
      return Icons.phone_missed_rounded;
    }
    return isVideo ? Icons.videocam_rounded : Icons.call_rounded;
  }

  Widget _buildAvatar(
    BuildContext context,
    bool isGroup,
    String currentUserId, {
    ActiveGroupCallInfo? activeGroupCall,
  }) {
    if (isGroup) {
      final convoProvider = context.watch<ConversationProvider>();
      final rawGroupAvatar = convoProvider.groupAvatarUrlFor(chat);
      final resolvedGroupAvatar =
          (rawGroupAvatar != null && rawGroupAvatar.isNotEmpty)
              ? resolveFileUrl(rawGroupAvatar)
              : null;
      final groupAvatar = resolvedGroupAvatar != null
          ? CircleAvatar(
              backgroundColor: Colors.pinkAccent.withValues(alpha: 0.15),
              backgroundImage: NetworkImage(resolvedGroupAvatar),
              onBackgroundImageError: (_, _) {},
            )
          : const CircleAvatar(
              backgroundColor: Colors.pinkAccent,
              child: Icon(Icons.group, color: Colors.white),
            );
      if (activeGroupCall == null) return groupAvatar;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          groupAvatar,
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  width: 2,
                ),
              ),
              child: Icon(
                activeGroupCall.isVideo
                    ? Icons.videocam_rounded
                    : Icons.call_rounded,
                color: Colors.white,
                size: 10,
              ),
            ),
          ),
        ],
      );
    }

    final other = chat.members
        .where(
          (m) => m.userId.trim() != currentUserId.trim() && m.leftAt == null,
        )
        .firstOrNull;
    final avatarUrl = other?.profileImageUrl;
    final initials = (other?.username.isNotEmpty == true)
        ? other!.username[0].toUpperCase()
        : '?';

    final avatarWidget = (avatarUrl != null && avatarUrl.isNotEmpty)
        ? CircleAvatar(
            backgroundColor: Colors.pinkAccent.withValues(alpha: 0.15),
            backgroundImage: NetworkImage(avatarUrl),
            onBackgroundImageError: (_, __) {},
          )
        : CircleAvatar(
            backgroundColor: Colors.pinkAccent,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          );

    final isOnline = other != null
        ? PresenceService().isOnline(other.userId)
        : false;

    if (!isOnline) {
      return avatarWidget;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatarWidget,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: Colors.greenAccent.shade400,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).scaffoldBackgroundColor,
                width: 2,
              ),
            ),
          ),
        ),
      ],
    );
  }

  IconData? _getMessageIcon(MessageType type) {
    switch (type) {
      case MessageType.IMAGE:
        return Icons.image;
      case MessageType.VIDEO:
        return Icons.videocam;
      case MessageType.VOICE:
        return Icons.mic;
      case MessageType.FILE:
        return Icons.insert_drive_file;
      case MessageType.CALL:
        return null;
      case MessageType.LIVE_LOCATION:
        return Icons.share_location_rounded;
      case MessageType.SYSTEM:
        return Icons.info_outline;
      case MessageType.TEXT:
      default:
        return null;
    }
  }

  String _getMessageLabel(BuildContext context, MessageResponse lastMsg) {
    switch (lastMsg.type) {
      case MessageType.IMAGE:
        return "Image";
      case MessageType.VIDEO:
        return "Video";
      case MessageType.VOICE:
        return "Voice Note";
      case MessageType.FILE:
        return "Document";
      case MessageType.CALL:
        return _callLabel(context, lastMsg.content);
      case MessageType.LIVE_LOCATION:
        return "Live Location";
      case MessageType.SYSTEM:
        return lastMsg.content;
      case MessageType.TEXT:
        return _cleanMarkdownAndShortcuts(lastMsg.displayContent);
    }
  }

  String _cleanMarkdownAndShortcuts(String raw) {
    var out = MessageShortcuts.apply(raw);
    out = out
        .replaceAll('***', '')
        .replaceAll('**', '')
        .replaceAll('*', '')
        .replaceAll('~~', '')
        .replaceAll('```', ' ')
        .replaceAll('`', '');
    return out.trim();
  }

  Widget _buildSubtitleContent(
    BuildContext context,
    MessageResponse? lastMsg,
    bool isMyMessage,
    bool hasUnreadMessage,
  ) {
    final Color textColor = hasUnreadMessage
        ? Colors.pinkAccent
        : Theme.of(context).colorScheme.onSurfaceVariant;

    final TextStyle textStyle = TextStyle(
      fontSize: 13,
      fontWeight: hasUnreadMessage ? FontWeight.bold : FontWeight.normal,
      color: textColor,
    );

    if (lastMsg == null) {
      return Text(
        "Tap to start chatting",
        style: textStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final IconData? iconData = lastMsg.type == MessageType.CALL
        ? _callIcon(lastMsg.content)
        : _getMessageIcon(lastMsg.type);
    final String label = _getMessageLabel(context, lastMsg);

    return Row(
      children: [
        if (isMyMessage) ...[
          Icon(
            lastMsg.isRead ? Icons.done_all_rounded : Icons.done_rounded,
            size: 15.5,
            color: lastMsg.isRead
                ? const Color(0xFF38BDF8)
                : textColor.withValues(alpha: 0.72),
          ),
          const SizedBox(width: 4),
        ],
        if (isMyMessage) ...[
          Text(
            context.watch<LanguageProvider>().tr('you_prefix'),
            style: textStyle,
          ),
        ],
        if (iconData != null) ...[
          Icon(iconData, size: 15, color: textColor),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isGroup = chat.type == ConversationType.GROUP;

    String chatName = chat.name ?? "";

    if (chatName.isEmpty && !isGroup) {
      final trimmedId = currentUserId.trim();
      final otherMembers = chat.members.where(
        (m) => m.userId.trim() != trimmedId && m.leftAt == null,
      );
      if (otherMembers.isNotEmpty) {
        chatName = otherMembers.first.username;
      }
    }

    if (chatName.isEmpty) {
      chatName = isGroup ? "Group Chat" : "Chat";
    }

    if (chatName.contains('#')) {
      chatName = MessageShortcuts.apply(chatName)
          .replaceAll('***', '')
          .replaceAll('**', '')
          .replaceAll('*', '')
          .replaceAll('`', '');
    }

    final avatarIcon = isGroup ? Icons.group : Icons.person;

    final lastMsg = chat.lastMessage;
    final bool hasUnreadMessage =
        lastMsg != null && !lastMsg.isRead && lastMsg.senderId != currentUserId;

    final bool isMyMessage =
        lastMsg != null && lastMsg.senderId == currentUserId;

    ActiveGroupCallInfo? activeGroupCall;
    if (isGroup) {
      try {
        activeGroupCall =
            context.select<ConversationProvider, ActiveGroupCallInfo?>(
          (p) => p.activeGroupCalls.values
              .where((c) => c.conversationId == chat.id)
              .firstOrNull,
        );
      } catch (_) {}
    }

    return ListenableBuilder(
      listenable: PresenceService(),
      builder: (context, child) {
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              Navigator.push(
                context,
                AnimatedPageRoute(
                  page: ConversationPage(
                    conversationId: chat.id,
                    chatName: chatName,
                    avatar: avatarIcon,
                    isGroup: isGroup,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  _buildAvatar(
                    context,
                    isGroup,
                    currentUserId,
                    activeGroupCall: activeGroupCall,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      chatName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: hasUnreadMessage
                                            ? FontWeight.w900
                                            : FontWeight.bold,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  if (!isGroup &&
                                      chat.members.any((m) => m.isBot))
                                    const BotBadge(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              DateTimeHelper.formatConversationPreview(
                                chat.lastMessageAt,
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: hasUnreadMessage
                                    ? Colors.pinkAccent
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                fontWeight: hasUnreadMessage
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: _buildSubtitleContent(
                                context,
                                lastMsg,
                                isMyMessage,
                                hasUnreadMessage,
                              ),
                            ),
                            if (activeGroupCall != null) ...[
                              const SizedBox(width: 8),
                              Material(
                                color: const Color(0xFF16A34A),
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    final callerMember = chat.members
                                        .where((m) =>
                                            m.userId ==
                                            activeGroupCall!.callerUserId)
                                        .firstOrNull;
                                    CallOverlayController.showGroupCall(
                                      context: context,
                                      conversationId: chat.id,
                                      groupName: chatName,
                                      isVideo: activeGroupCall!.isVideo,
                                      localUserId: currentUserId,
                                      callerUserId:
                                          activeGroupCall.callerUserId,
                                      callerUsername:
                                          callerMember?.username ??
                                              activeGroupCall.callerUserId,
                                      callSessionId:
                                          activeGroupCall.callSessionId,
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          activeGroupCall.isVideo
                                              ? Icons.videocam_rounded
                                              : Icons.call_rounded,
                                          color: Colors.white,
                                          size: 12,
                                        ),
                                        const SizedBox(width: 4),
                                        const Text(
                                          'Join',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (hasUnreadMessage) ...[
                              const SizedBox(width: 6),
                              Container(
                                width: 9,
                                height: 9,
                                decoration: const BoxDecoration(
                                  color: Colors.pinkAccent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
