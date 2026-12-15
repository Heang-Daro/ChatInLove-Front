import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import '../../service/BotService.dart';
import '../../service/CallOverlayController.dart';
import '../../service/PresenceService.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/BotBadge.dart';
import '../../util/DateTimeHelper.dart';
import '../../util/responsive_breakpoints.dart';
import '../ConversationPage.dart';
import 'GroupCallMessageCard.dart';
import 'message_shortcuts.dart';

class ConversationTile extends StatelessWidget {
  final ConversationResponse chat;
  final String currentUserId;
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectChat;
  final bool selected;
  final ValueChanged<bool>? onHover;

  const ConversationTile({
    super.key,
    required this.chat,
    required this.currentUserId,
    this.onSelectChat,
    this.selected = false,
    this.onHover,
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
        isActive = context.select<ConversationProvider, bool>(
          (p) =>
              p.activeGroupCalls.containsKey(sessionId) ||
              p.activeGroupCalls.values.any((c) => c.conversationId == chat.id),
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

      final groupAvatar = CircleAvatar(
        radius: 24,
        backgroundColor: const Color(0xFFF3E8FF),
        child: resolvedGroupAvatar != null
            ? ClipOval(
                child: Image.network(
                  resolvedGroupAvatar,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => const Icon(
                    Icons.groups_rounded,
                    color: AppColors.primary,
                    size: 26,
                  ),
                ),
              )
            : const Icon(
                Icons.groups_rounded,
                color: AppColors.primary,
                size: 26,
              ),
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
                  color: Theme.of(context).cardColor,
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
    final avatarUrl = other?.profileImageUrl?.trim();
    final hasUrl = avatarUrl != null && avatarUrl.isNotEmpty;
    final initials = (other?.username.isNotEmpty == true)
        ? other!.username[0].toUpperCase()
        : '?';

    final isInLoveOfficial = chat.permissions.isOfficial ||
        (other != null &&
            (other.username.trim().toLowerCase() == 'in_love' ||
                other.username.trim().toLowerCase() == 'in love'));

    Widget buildFallbackAvatar() {
      if (isInLoveOfficial) {
        return ClipOval(
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: 48,
            height: 48,
            fit: BoxFit.cover,
          ),
        );
      }
      return Text(
        initials,
        style: const TextStyle(
          color: AppColors.primary,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      );
    }

    final avatarWidget = CircleAvatar(
      radius: 24,
      backgroundColor: AppColors.primary.withValues(alpha: 0.14),
      child: hasUrl
          ? ClipOval(
              child: Image.network(
                resolveFileUrl(avatarUrl),
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    buildFallbackAvatar(),
              ),
            )
          : buildFallbackAvatar(),
    );

    if (isInLoveOfficial) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          avatarWidget,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF00B87C), Color(0xFF1D6FE8)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).cardColor,
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.verified_user_outlined,
                size: 11,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
    }

    final isOnline =
        other != null ? PresenceService().isOnline(other.userId) : false;

    if (!isOnline) {
      return avatarWidget;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatarWidget,
        Positioned(
          right: 1,
          bottom: 1,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: Colors.greenAccent.shade700,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).cardColor,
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
        return Icons.image_rounded;
      case MessageType.VIDEO:
        return Icons.videocam_rounded;
      case MessageType.VOICE:
        return Icons.mic_rounded;
      case MessageType.FILE:
        return Icons.insert_drive_file_rounded;
      case MessageType.CALL:
        return null;
      case MessageType.LIVE_LOCATION:
        return Icons.share_location_rounded;
      case MessageType.SYSTEM:
        return Icons.info_outline_rounded;
      case MessageType.TEXT:
        return null;
    }
  }

  String _getMessageLabel(BuildContext context, MessageResponse lastMsg) {
    switch (lastMsg.type) {
      case MessageType.IMAGE:
        return "Photo";
      case MessageType.VIDEO:
        return "Video";
      case MessageType.VOICE:
        return "Voice message";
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
    final colors = Theme.of(context).colorScheme;
    final Color textColor = hasUnreadMessage
        ? colors.onSurface
        : colors.onSurfaceVariant;

    final TextStyle textStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: hasUnreadMessage ? FontWeight.w600 : FontWeight.normal,
      color: textColor,
      height: 1.35,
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
    final colors = Theme.of(context).colorScheme;

    String chatName = chat.name?.trim() ?? "";

    if (!isGroup) {
      final trimmedId = currentUserId.trim();
      final peerMember = chat.members
          .where((m) => m.userId.trim() != trimmedId && m.leftAt == null)
          .firstOrNull;
      if (peerMember != null) {
        final hasDistinctChatName =
            chatName.isNotEmpty && chatName != peerMember.username.trim();
        if (!hasDistinctChatName) {
          chatName = peerMember.effectiveName;
        }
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
      listenable: Listenable.merge([
        PresenceService(),
        BotService.botNamesVersion,
      ]),
      builder: (context, child) {
        String effectiveTileName = chatName;
        if (!isGroup) {
          final trimmedId = currentUserId.trim();
          final peerMember = chat.members
              .where((m) => m.userId.trim() != trimmedId && m.leftAt == null)
              .firstOrNull;
          if (peerMember != null && peerMember.isBot) {
            final cachedName = BotService.cachedBotName(
              userId: peerMember.userId,
              username: peerMember.username,
            );
            if (cachedName != null && cachedName.isNotEmpty) {
              effectiveTileName = cachedName;
            }
          }
        }
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: isDark ? 0.10 : 0.45)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              hoverColor: Colors.white.withValues(alpha: isDark ? 0.05 : 0.22),
              onHover: onHover,
              onTap: () {
                if (ResponsiveBreakpoints.isDesktop(context) &&
                    onSelectChat != null) {
                  onSelectChat!(chat.id, effectiveTileName, avatarIcon, isGroup);
                  return;
                }
                Navigator.push(
                  context,
                  AnimatedPageRoute(
                    page: ConversationPage(
                      conversationId: chat.id,
                      chatName: effectiveTileName,
                      avatar: avatarIcon,
                      isGroup: isGroup,
                    ),
                  ),
                );
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                child: Row(
                  children: [
                    _buildAvatar(
                      context,
                      isGroup,
                      currentUserId,
                      activeGroupCall: activeGroupCall,
                    ),
                    const SizedBox(width: 14),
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
                                        effectiveTileName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: hasUnreadMessage
                                              ? FontWeight.w800
                                              : FontWeight.w700,
                                          color: colors.onSurface,
                                          height: 1.3,
                                        ),
                                      ),
                                    ),
                                    if (!isGroup &&
                                        (chat.permissions.isOfficial ||
                                            chat.members.any(
                                              (m) =>
                                                  m.userId != currentUserId &&
                                                  isOfficialSystemAccount(
                                                    m.username,
                                                    displayName: effectiveTileName,
                                                    isBot: m.isBot,
                                                  ),
                                            )))
                                      const OfficialVerifiedBadge()
                                    else ...[
                                      if (!isGroup &&
                                          (chat.permissions.isVerified ||
                                              chat.members.any(
                                                (m) =>
                                                    m.userId != currentUserId &&
                                                    m.isVerified,
                                              )))
                                        const VerifiedBadge(),
                                      if (!isGroup &&
                                          chat.members.any((m) => m.isBot))
                                        const BotBadge(),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                DateTimeHelper.formatConversationPreview(
                                  chat.lastMessageAt,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: hasUnreadMessage
                                      ? Colors.pinkAccent
                                      : colors.onSurfaceVariant,
                                  fontWeight: hasUnreadMessage
                                      ? FontWeight.bold
                                      : FontWeight.w500,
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
                                GestureDetector(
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
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE6F4EA),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Text(
                                      'Join',
                                      style: TextStyle(
                                        color: Color(0xFF1E8E3E),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              if (hasUnreadMessage) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  constraints: const BoxConstraints(
                                    minWidth: 20,
                                    minHeight: 20,
                                  ),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFB0124A),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(
                                    child: Text(
                                      '1',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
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
          ),
        );
      },
    );
  }
}
