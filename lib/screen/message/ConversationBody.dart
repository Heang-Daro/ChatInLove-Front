import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/LiveLocationSessionModel.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/screen/UserProfileScreen.dart';
import 'package:love_in_chat/screen/message/ProfileShareMessageCard.dart';
import 'package:love_in_chat/service/BotService.dart';
import 'package:love_in_chat/service/ProfileShareService.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/BotBadge.dart';
import 'package:love_in_chat/screen/message/CallMessageBubble.dart';
import 'package:love_in_chat/screen/message/FileMessageBubble.dart';
import 'package:love_in_chat/screen/message/GroupCallMessageCard.dart';
import 'package:love_in_chat/screen/message/ImageMessageBubble.dart';
import 'package:love_in_chat/screen/message/LocationMessageWidgets.dart';
import 'package:love_in_chat/screen/message/MessageOptionsSheet.dart';
import 'package:love_in_chat/screen/message/SystemMessageBubble.dart';
import 'package:love_in_chat/screen/message/VideoMessageBubble.dart';
import 'package:love_in_chat/screen/message/VoiceMessageBubble.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';
import 'package:love_in_chat/screen/message/message_shortcuts.dart';
import 'package:love_in_chat/widget/message_link_preview_card.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/responsive_breakpoints.dart';

class ConversationBody extends StatefulWidget {
  final ScrollController? scrollController;

  const ConversationBody({super.key, this.scrollController});

  @override
  State<ConversationBody> createState() => _ConversationBodyState();
}

class _ConversationBodyState extends State<ConversationBody> {
  String? _editingMessageId;
  bool _dismissedLockedKeyBanner = false;
  bool _requestedOwnFingerprint = false;
  final Set<String> _handledSecurityAlertIds = {};
  final TextEditingController _editController = TextEditingController();

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  void _startEditing(MessageResponse message) {
    setState(() {
      _editingMessageId = message.id;
      _editController.text = message.displayContent;
    });
  }

  void _cancelEditing() {
    setState(() {
      _editingMessageId = null;
      _editController.clear();
    });
  }

  Future<void> _saveEditing(MessageResponse message) async {
    final newContent = _editController.text.trim();
    if (newContent.isEmpty || newContent == message.displayContent) {
      _cancelEditing();
      return;
    }

    final authProvider = context.read<AuthProvider>();
    final convoProvider = context.read<ConversationProvider>();
    final msgId = message.id;

    _cancelEditing();

    final success = await convoProvider.editMessage(
      authProvider,
      msgId,
      newContent,
    );
    if (!mounted) return;
    if (!success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Failed to edit message. Please check permissions and connection.",
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  bool _isUploadedMediaUrl(String content) {
    final trimmed = content.trim();
    return trimmed.startsWith('/') ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://');
  }

  static const List<Color> _groupSenderPaletteLight = [
    Color(0xFFE11D48), // Rose
    Color(0xFF7C3AED), // Violet
    Color(0xFF0284C7), // Sky Blue
    Color(0xFF059669), // Emerald
    Color(0xFFD97706), // Amber
    Color(0xFFDB2777), // Pink
    Color(0xFF4F46E5), // Indigo
    Color(0xFF0D9488), // Teal
    Color(0xFFEA580C), // Orange
    Color(0xFF9333EA), // Purple
  ];

  static const List<Color> _groupSenderPaletteDark = [
    Color(0xFFFB7185), // Rose 400
    Color(0xFFA78BFA), // Violet 400
    Color(0xFF38BDF8), // Sky 400
    Color(0xFF34D399), // Emerald 400
    Color(0xFFFBBF24), // Amber 400
    Color(0xFFF472B6), // Pink 400
    Color(0xFF818CF8), // Indigo 400
    Color(0xFF2DD4BF), // Teal 400
    Color(0xFFFB923C), // Orange 400
    Color(0xFFC084FC), // Purple 400
  ];

  Color _groupSenderColor(
    String senderId, {
    bool isBot = false,
    bool isDark = false,
  }) {
    if (isBot) {
      return isDark ? const Color(0xFFF472B6) : AppColors.primary;
    }
    final palette = isDark ? _groupSenderPaletteDark : _groupSenderPaletteLight;
    if (senderId.isEmpty) return palette.first;
    int hash = 2166136261;
    for (final code in senderId.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  Widget _buildGroupSenderAvatar({
    required BuildContext context,
    required String senderId,
    required String senderName,
    required String username,
    required String? avatarUrl,
    required bool isBot,
    required bool isVerified,
    required Color senderColor,
  }) {
    final trimmedUrl = avatarUrl?.trim();
    final hasUrl = trimmedUrl != null && trimmedUrl.isNotEmpty;
    final initial = senderName.trim().isNotEmpty
        ? senderName.trim()[0].toUpperCase()
        : '?';

    return GestureDetector(
      onTap: () {
        final user = UserResponse(
          id: senderId,
          username: username,
          displayName: senderName,
          email: '',
          profileImageUrl: avatarUrl,
          isBot: isBot,
          isVerified: isVerified,
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UserProfileScreen.visitor(user: user),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: senderColor.withValues(alpha: 0.55),
            width: 1.5,
          ),
        ),
        child: CircleAvatar(
          radius: 13.5,
          backgroundColor: senderColor.withValues(alpha: 0.16),
          child: hasUrl
              ? ClipOval(
                  child: Image.network(
                    resolveFileUrl(trimmedUrl),
                    width: 27,
                    height: 27,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Text(
                      initial,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: senderColor,
                      ),
                    ),
                  ),
                )
              : Text(
                  initial,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: senderColor,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildQuotedReply(
    BuildContext context,
    MessageResponse message,
    bool isMe,
    bool isDark, {
    bool isMedia = false,
  }) {
    final reply = message.replyToMessage;
    if (reply == null) return const SizedBox.shrink();

    final cachedBot = BotService.cachedBotName(
      userId: reply.senderId,
      username: reply.senderUsername,
    );
    final senderLabel = (cachedBot != null && cachedBot.isNotEmpty)
        ? cachedBot
        : (reply.senderUsername.isNotEmpty ? reply.senderUsername : 'Message');

    final previewText = reply.content.trim().isNotEmpty
        ? reply.content.trim()
        : reply.type.name;

    return Container(
      width: double.infinity,
      margin: isMedia
          ? const EdgeInsets.fromLTRB(8, 8, 8, 6)
          : const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.black.withValues(alpha: 0.18)
            : (isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.05)),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(
            color: isMe ? Colors.white : AppColors.primary,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            senderLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isMe ? Colors.white : AppColors.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            previewText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: isMe
                  ? Colors.white70
                  : (isDark ? Colors.grey.shade300 : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReactions(
    BuildContext context,
    MessageResponse message,
    bool isMe,
    bool isDark, {
    bool isMedia = false,
  }) {
    final reactions = message.reactions;
    if (reactions == null || reactions.isEmpty) return const SizedBox.shrink();

    final Map<String, List<String>> counts = {};
    for (final r in reactions) {
      counts.putIfAbsent(r.emoji, () => []).add(r.userId);
    }

    final auth = context.read<AuthProvider>();
    final convo = context.read<ConversationProvider>();
    final currentUserId = auth.currentUserId ?? '';

    return Padding(
      padding: isMedia
          ? const EdgeInsets.fromLTRB(10, 6, 10, 4)
          : const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: counts.entries.map((entry) {
          final emoji = entry.key;
          final userIds = entry.value;
          final count = userIds.length;
          final reactedByMe = userIds.contains(currentUserId);

          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => convo.toggleReaction(auth, message.id, emoji),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: reactedByMe
                    ? (isMe
                        ? Colors.white.withValues(alpha: 0.28)
                        : AppColors.primary.withValues(alpha: 0.16))
                    : (isMe
                        ? Colors.black.withValues(alpha: 0.15)
                        : (isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade200)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: reactedByMe
                      ? (isMe ? Colors.white : AppColors.primary)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 12.5)),
                  if (count > 1) ...[
                    const SizedBox(width: 3),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isMe
                            ? Colors.white
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPendingMediaContent(MessageResponse message, bool isMe) {
    final IconData icon;
    final String label;
    switch (message.type) {
      case MessageType.IMAGE:
        icon = Icons.image_outlined;
        label = message.isFailed ? 'Image failed to send' : 'Sending image...';
        break;
      case MessageType.VIDEO:
        icon = Icons.videocam_outlined;
        label = message.isFailed ? 'Video failed to send' : 'Sending video...';
        break;
      case MessageType.VOICE:
        icon = Icons.mic_none_rounded;
        label = message.isFailed ? 'Voice failed to send' : 'Sending voice note...';
        break;
      default:
        icon = Icons.insert_drive_file_outlined;
        label = message.content.isNotEmpty ? message.content : 'Sending file...';
        break;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: isMe ? Colors.white : Colors.pinkAccent),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMe ? Colors.white : null,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageContent(
    BuildContext context,
    MessageResponse message,
    bool isMe,
  ) {
    final convoProvider = context.read<ConversationProvider>();
    final pendingBytes = convoProvider.pendingBytesFor(message.id);
    final pendingFile = convoProvider.pendingFileFor(message.id);
    final bool hasLocalImagePreview =
        message.type == MessageType.IMAGE &&
        !message.isFailed &&
        (pendingBytes != null || pendingFile != null);

    final bool isPendingMedia =
        (message.isSending || message.isFailed) &&
        ((message.type == MessageType.IMAGE && !hasLocalImagePreview) ||
            message.type == MessageType.VIDEO ||
            (message.type == MessageType.VOICE && message.isFailed) ||
            message.type == MessageType.FILE) &&
        !_isUploadedMediaUrl(message.content);
    if (isPendingMedia) {
      return _buildPendingMediaContent(message, isMe);
    }

    switch (message.type) {
      case MessageType.IMAGE:
        return ImageMessageBubble(
          message: message,
          isMe: isMe,
          localBytes: pendingBytes,
          localFile: pendingFile,
        );

      case MessageType.VOICE:
        return VoiceMessageBubble(
          audioUrl: message.mediaUrl,
          localBytes: pendingBytes,
          isMe: isMe,
        );

      case MessageType.VIDEO:
        return VideoMessageBubble(
          videoUrl: message.mediaUrl,
          message: message,
          isMe: isMe,
        );

      case MessageType.FILE:
        return FileMessageBubble(message: message, isMe: isMe);

      case MessageType.CALL:
        if (GroupCallMessageCard.isGroupCallMessage(message.content)) {
          return GroupCallMessageCard(message: message, isMe: isMe);
        }
        return CallMessageBubble(content: message.content, isMe: isMe);

      case MessageType.LIVE_LOCATION:
        final liveData = LiveLocationSessionData.tryParseFromMessage(
          content: message.content,
          messageId: message.id,
          conversationId: message.conversationId,
          senderId: message.senderId,
          senderUsername: message.senderUsername,
          createdAt: message.createdAt,
        );
        if (liveData != null) {
          return LiveLocationMessageCard(
            initialData: liveData,
            isMe: isMe,
            createdAt: message.createdAt,
            isRead: message.isRead,
          );
        }
        return const Text('Live Location');

      case MessageType.SYSTEM:
        return SystemMessageBubble(message: message);

      case MessageType.TEXT:
        final isEditingThis = _editingMessageId == message.id;

        if (isEditingThis) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _editController,
                autofocus: true,
                maxLines: null,
                style: TextStyle(
                  color: isMe
                      ? Colors.white
                      : Theme.of(context).textTheme.bodyLarge?.color,
                  fontSize: 14.5,
                ),
                decoration: InputDecoration(
                  hintText: "Edit message...",
                  hintStyle: TextStyle(
                    color: isMe ? Colors.white60 : Colors.grey,
                  ),
                  isDense: true,
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: isMe ? Colors.white70 : Colors.pinkAccent,
                    ),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: isMe ? Colors.white : Colors.pinkAccent,
                      width: 1.5,
                    ),
                  ),
                ),
                onSubmitted: (_) => _saveEditing(message),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  InkWell(
                    onTap: _cancelEditing,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        "Cancel",
                        style: TextStyle(
                          fontSize: 11,
                          color: isMe ? Colors.white70 : Colors.grey.shade600,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _saveEditing(message),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isMe ? Colors.white : Colors.pinkAccent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        "Save",
                        style: TextStyle(
                          fontSize: 11,
                          color: isMe ? Colors.pinkAccent : Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        final sharedProfile = ProfileShareService.tryParseProfileMessage(
          message.displayContent,
        );
        if (sharedProfile != null) {
          return ProfileShareMessageCard(data: sharedProfile, isMe: isMe);
        }

        final locationData = LocationMessageData.tryParse(
          message.displayContent,
        );
        if (locationData != null) {
          return LocationMessageCard(
            data: locationData,
            isMe: isMe,
            createdAt: message.createdAt,
            isRead: message.isRead,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FormattedMessageText(
              message.displayContent,
              isMe: isMe,
              style: TextStyle(
                color: isMe
                    ? Colors.white
                    : Theme.of(context).textTheme.bodyLarge?.color,
                fontSize: 14.5,
              ),
              mentionDisplayResolver: (username) {
                final activeConvo = convoProvider.activeConversationId != null
                    ? convoProvider
                        .findConversation(convoProvider.activeConversationId!)
                    : null;
                final lower = username.trim().toLowerCase();
                final member = activeConvo?.members
                    .where((m) => m.username.trim().toLowerCase() == lower)
                    .firstOrNull;
                if (member == null) return username;
                if (member.isBot) {
                  final cached = BotService.cachedBotName(
                    userId: member.userId,
                    username: member.username,
                  );
                  if (cached != null && cached.isNotEmpty) return cached;
                }
                return member.effectiveName;
              },
              onMentionTap: (username) {
                final activeConvo = convoProvider.activeConversationId != null
                    ? convoProvider
                        .findConversation(convoProvider.activeConversationId!)
                    : null;
                final lower = username.trim().toLowerCase();
                final member = activeConvo?.members
                    .where((m) => m.username.trim().toLowerCase() == lower)
                    .firstOrNull;
                if (member == null) return;
                final cachedBot = member.isBot
                    ? BotService.cachedBotName(
                        userId: member.userId,
                        username: member.username,
                      )
                    : null;
                final user = UserResponse(
                  id: member.userId,
                  username: member.username,
                  displayName: (cachedBot != null && cachedBot.isNotEmpty)
                      ? cachedBot
                      : member.effectiveName,
                  email: '',
                  profileImageUrl: member.profileImageUrl,
                  isBot: member.isBot,
                  isVerified: member.isVerified,
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => UserProfileScreen.visitor(user: user),
                  ),
                );
              },
            ),
            MessageLinkPreviewCard(
              text: message.displayContent,
              isMe: isMe,
            ),
          ],
        );
    }
  }

  Widget _buildKeyStorageErrorBanner(
    BuildContext context,
    AuthProvider authProvider,
    ConversationProvider convoProvider,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.redAccent.withValues(alpha: 0.16)
            : Colors.red.shade50,
        border: Border(
          bottom: BorderSide(
            color: Colors.redAccent.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: isDark ? Colors.red.shade200 : Colors.red.shade700,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Unable to access encryption keys in secure storage. Sending encrypted messages is paused.',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.red.shade100 : Colors.red.shade900,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              final ok = await convoProvider.retryE2eeKeyStorage(authProvider);
              if (!context.mounted) return;
              if (!ok) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not unlock encryption keys. Please try again.',
                      ),
                    ),
                  );
              }
            },
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Retry', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildLockedKeyBanner(
    BuildContext context,
    AuthProvider authProvider,
    ConversationProvider convoProvider,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final syncing = convoProvider.e2eeKeySyncInProgress;
    final ownFingerprint = convoProvider.ownKeySyncFingerprint;
    if (ownFingerprint == null && !_requestedOwnFingerprint) {
      _requestedOwnFingerprint = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        convoProvider.loadOwnKeySyncFingerprint(authProvider);
      });
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.amber.withValues(alpha: 0.14)
            : Colors.amber.shade50,
        border: Border(
          bottom: BorderSide(
            color: Colors.amber.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.vpn_key_outlined,
              size: 18,
              color: isDark ? Colors.amber.shade300 : Colors.amber.shade800,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Some incoming media/messages were encrypted for another device session.',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.amber.shade100 : Colors.amber.shade900,
                  ),
                ),
                if (ownFingerprint != null && ownFingerprint.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Your device code: $ownFingerprint',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color:
                          isDark ? Colors.amber.shade200 : Colors.amber.shade900,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: syncing
                          ? null
                          : () async {
                              await convoProvider
                                  .requestKeySyncFromOtherDevice(authProvider);
                              if (!context.mounted) return;
                              final code = convoProvider.ownKeySyncFingerprint;
                              if (convoProvider.hasMissingServerE2eeKey) {
                                final codeHint = (code != null && code.isNotEmpty)
                                    ? ' Verify code $code on your other device, or tap Use Phone.'
                                    : ' Keep your other device online or tap Use Phone for new messages.';
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Approval required on your other device.$codeHint',
                                      ),
                                    ),
                                  );
                              }
                            },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: syncing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'Restore keys from another device',
                              style: TextStyle(fontSize: 12),
                            ),
                    ),
                    TextButton(
                      onPressed: syncing
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text(
                                    'Use this phone for new messages?',
                                  ),
                                  content: const Text(
                                    'Contacts will encrypt all new incoming photos and messages for this phone. Older messages locked on another device stay locked until that device connects online to sync.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Use This Phone'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true || !context.mounted) return;
                              final ok = await convoProvider
                                  .activateCurrentDeviceE2eeKey(authProvider);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Updated! New incoming messages will decrypt on this phone.'
                                          : 'Could not update encryption key. Check connection.',
                                    ),
                                  ),
                                );
                            },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Use Phone',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => setState(() => _dismissedLockedKeyBanner = true),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.close, size: 16, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnreadDivider(BuildContext context, int unreadCount) {
    final label = unreadCount > 1
        ? '$unreadCount Unread Messages'
        : 'Unread Message';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Divider(
              color: Colors.pinkAccent.withValues(alpha: 0.35),
              thickness: 1,
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.pinkAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.pinkAccent.withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.pinkAccent,
              ),
            ),
          ),
          Expanded(
            child: Divider(
              color: Colors.pinkAccent.withValues(alpha: 0.35),
              thickness: 1,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Consumer<ConversationProvider>(
        builder: (context, convoProvider, child) {
          if (convoProvider.isLoadingMessages &&
              convoProvider.currentMessages.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.pinkAccent),
            );
          }

          final messages = convoProvider.currentMessages;
          final typingUser = convoProvider.activeTypingUser;

          if (messages.isEmpty && typingUser == null) {
            return const Center(
              child: Text(
                'No messages yet. Say hello!',
                style: TextStyle(color: Colors.grey),
              ),
            );
          }

          final authProvider = Provider.of<AuthProvider>(
            context,
            listen: false,
          );
          final currentUserId = authProvider.currentUserId ?? "";
          final latestReadOutgoingId = messages
              .where((m) => m.senderId == currentUserId && m.isRead)
              .map((m) => m.id)
              .firstOrNull;
          final firstUnreadId = convoProvider.firstUnreadIncomingMessageId;
          final unreadCount = convoProvider.unreadDividerCount;
          final hasLockedIncoming = convoProvider.hasMissingServerE2eeKey &&
              messages.any(
                (m) =>
                    m.isEncrypted &&
                    m.decryptedContent == null &&
                    m.senderId != currentUserId,
              );
          final totalItemCount =
              messages.length +
              (typingUser != null ? 1 : 0) +
              (convoProvider.isLoadingMoreMessages ? 1 : 0);

          final listView = LayoutBuilder(
            builder: (context, constraints) {
              final bubbleMaxWidth = ResponsiveBreakpoints.getMessageMaxWidth(
                context,
                availableWidth: constraints.maxWidth,
              );
              return ListView.builder(
                controller: widget.scrollController,
                reverse: true,
                padding: const EdgeInsets.all(12),
                itemCount: totalItemCount,
                itemBuilder: (context, index) {
              if (convoProvider.isLoadingMoreMessages &&
                  index == totalItemCount - 1) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.0),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.pinkAccent,
                        strokeWidth: 2,
                      ),
                    ),
                  ),
                );
              }

              if (typingUser != null && index == 0) {
                final activeConvo = convoProvider.conversations
                    .where((c) => c.id == convoProvider.activeConversationId)
                    .firstOrNull;
                final isGroup = activeConvo?.type == ConversationType.GROUP;
                String? typingAvatarUrl;
                if (isGroup && activeConvo != null) {
                  final typingUserId = convoProvider.activeTypingUserId;
                  final member = activeConvo.members
                      .where((m) =>
                          (typingUserId != null &&
                              typingUserId.isNotEmpty &&
                              m.userId == typingUserId) ||
                          m.username == typingUser)
                      .firstOrNull;
                  typingAvatarUrl = member?.profileImageUrl;
                }
                return TypingIndicator(
                  username: typingUser,
                  avatarUrl: typingAvatarUrl,
                  isGroup: isGroup,
                );
              }

              final messageIndex = typingUser != null ? index - 1 : index;
              final message = messages[messageIndex];
              final bool isMe = message.senderId == currentUserId;
              final activeConvo = convoProvider.activeConversationId != null
                  ? convoProvider
                      .findConversation(convoProvider.activeConversationId!)
                  : null;
              final bool isGroupConvo =
                  activeConvo?.type == ConversationType.GROUP;
              final bool showGroupSenderInfo =
                  isGroupConvo && !isMe && message.type != MessageType.SYSTEM;

              final prevAbove = messageIndex + 1 < messages.length
                  ? messages[messageIndex + 1]
                  : null;
              final nextBelow =
                  messageIndex - 1 >= 0 ? messages[messageIndex - 1] : null;
              final bool showGroupSenderName =
                  showGroupSenderInfo &&
                  (prevAbove == null ||
                      prevAbove.type == MessageType.SYSTEM ||
                      prevAbove.senderId != message.senderId);
              final bool showGroupSenderAvatar =
                  showGroupSenderInfo &&
                  (nextBelow == null ||
                      nextBelow.type == MessageType.SYSTEM ||
                      nextBelow.senderId != message.senderId);

              final senderMember = (showGroupSenderInfo && activeConvo != null)
                  ? activeConvo.members
                      .where((m) => m.userId == message.senderId)
                      .firstOrNull
                  : null;
              final bool isSenderBot = senderMember?.isBot == true;
              final bool isSenderVerified = senderMember?.isVerified == true;
              final String? cachedBotTitle = isSenderBot
                  ? BotService.cachedBotName(
                      userId: senderMember!.userId,
                      username: senderMember.username,
                    )
                  : null;
              final String groupSenderName = (cachedBotTitle != null &&
                      cachedBotTitle.isNotEmpty)
                  ? cachedBotTitle
                  : (senderMember?.effectiveName ??
                      (message.senderUsername.isNotEmpty
                          ? message.senderUsername
                          : 'Member'));
              final double effectiveBubbleMaxWidth = showGroupSenderInfo
                  ? (bubbleMaxWidth - 38).clamp(180.0, bubbleMaxWidth)
                  : bubbleMaxWidth;
              final bool isDarkTheme =
                  Theme.of(context).brightness == Brightness.dark;
              final Color? groupSenderColor = showGroupSenderInfo
                  ? _groupSenderColor(
                      message.senderId,
                      isBot: isSenderBot,
                      isDark: isDarkTheme,
                    )
                  : null;

              final Widget messageWidget;
              if (message.type == MessageType.SYSTEM) {
                messageWidget = _buildMessageContent(context, message, isMe);
              } else {
                final bool isLocation =
                    message.type == MessageType.TEXT &&
                    _editingMessageId != message.id &&
                    LocationMessageData.tryParse(message.content) != null;
                final bool isMediaType =
                    message.type == MessageType.IMAGE ||
                    message.type == MessageType.VIDEO ||
                    message.type == MessageType.LIVE_LOCATION ||
                    isLocation;
                final bool hasLocalImagePreview =
                    message.type == MessageType.IMAGE &&
                    !message.isFailed &&
                    (convoProvider.pendingBytesFor(message.id) != null ||
                        convoProvider.pendingFileFor(message.id) != null);
                final bool isPendingUnuploadedMedia =
                    (message.isSending || message.isFailed) &&
                    ((message.type == MessageType.IMAGE &&
                            !hasLocalImagePreview) ||
                        message.type == MessageType.VIDEO ||
                        (message.type == MessageType.VOICE &&
                            message.isFailed) ||
                        message.type == MessageType.FILE) &&
                    !_isUploadedMediaUrl(message.content);
                final bool isMedia = isMediaType && !isPendingUnuploadedMedia;
                final bool isEdited = message.editedAt != null;
                final bool isPendingOrFailed =
                    isMe && (message.isSending || message.isFailed);

                messageWidget = TweenAnimationBuilder<double>(
                key: ValueKey(message.stableKey),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, value, animChild) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - value) * 12),
                      child: animChild,
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: isMe
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: isMe
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (showGroupSenderInfo) ...[
                            if (showGroupSenderAvatar)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: _buildGroupSenderAvatar(
                                  context: context,
                                  senderId: message.senderId,
                                  senderName: groupSenderName,
                                  username: senderMember?.username ??
                                      message.senderUsername,
                                  avatarUrl: senderMember?.profileImageUrl,
                                  isBot: isSenderBot,
                                  isVerified: isSenderVerified,
                                  senderColor: groupSenderColor!,
                                ),
                              )
                            else
                              const SizedBox(width: 30),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Column(
                              crossAxisAlignment: isMe
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showGroupSenderName)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 6,
                                      bottom: 2,
                                      top: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            groupSenderName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: groupSenderColor,
                                            ),
                                          ),
                                        ),
                                        if (isSenderVerified)
                                          const VerifiedBadge(size: 13),
                                        if (isSenderBot) const BotBadge(),
                                      ],
                                    ),
                                  ),
                                Builder(
                                  builder: (bubbleContext) => GestureDetector(
                          onTap: message.isFailed && isMe
                              ? () => convoProvider.retrySendMessage(
                                    authProvider,
                                    message.id,
                                  )
                              : null,
                          onLongPress: isPendingOrFailed
                              ? null
                              : () => MessageOptionsSheet.showOptions(
                                    context: bubbleContext,
                                    message: message,
                                    isMe: isMe,
                                    onStartEditing: () => _startEditing(message),
                                    onReply: () => convoProvider.setReplyingToMessage(message),
                                  ),
                          child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: isMedia
                                ? EdgeInsets.zero
                                : const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                            constraints: BoxConstraints(
                              maxWidth: effectiveBubbleMaxWidth,
                            ),
                            decoration: BoxDecoration(
                              gradient: isMe && !isMedia
                                  ? LinearGradient(
                                      colors: message.isFailed
                                          ? [
                                              Colors.redAccent.shade200,
                                              Colors.redAccent.shade400,
                                            ]
                                          : [
                                              Colors.pinkAccent.shade200,
                                              Colors.pinkAccent.shade400,
                                            ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    )
                                  : null,
                              color: isMe
                                  ? null
                                  : (groupSenderColor != null
                                      ? Color.alphaBlend(
                                          groupSenderColor.withValues(
                                            alpha: isDarkTheme ? 0.13 : 0.07,
                                          ),
                                          Theme.of(context).cardColor,
                                        )
                                      : Theme.of(context).cardColor),
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(18),
                                topRight: const Radius.circular(18),
                                bottomLeft: Radius.circular(isMe ? 18 : 4),
                                bottomRight: Radius.circular(isMe ? 4 : 18),
                              ),
                              border: isMe
                                  ? null
                                  : Border.all(
                                      color: (groupSenderColor ?? Colors.pink)
                                          .withValues(
                                        alpha: groupSenderColor != null
                                            ? (isDarkTheme ? 0.38 : 0.28)
                                            : 0.15,
                                      ),
                                    ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildQuotedReply(
                                  context,
                                  message,
                                  isMe,
                                  isDarkTheme,
                                  isMedia: isMedia,
                                ),
                                _buildMessageContent(context, message, isMe),
                                _buildReactions(
                                  context,
                                  message,
                                  isMe,
                                  isDarkTheme,
                                  isMedia: isMedia,
                                ),
                                if (message.metadata?.caption != null &&
                                    message.metadata!.caption!
                                        .trim()
                                        .isNotEmpty) ...[
                                  Padding(
                                    padding: isMedia
                                        ? const EdgeInsets.fromLTRB(
                                            12, 8, 12, 10)
                                        : const EdgeInsets.only(top: 6),
                                    child: Text(
                                      message.metadata!.caption!.trim(),
                                      style: TextStyle(
                                        fontSize: 14,
                                        height: 1.35,
                                        color: isMe
                                            ? Colors.white
                                            : Theme.of(context)
                                                .textTheme
                                                .bodyLarge
                                                ?.color,
                                      ),
                                    ),
                                  ),
                                ],
                                if (!isMedia) ...[
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (message.isEncrypted) ...[
                                        Icon(
                                          Icons.lock_outline_rounded,
                                          size: 10.5,
                                          color: isMe
                                              ? Colors.white70
                                              : Colors.grey,
                                        ),
                                        const SizedBox(width: 3),
                                      ],
                                      if (isEdited) ...[
                                        Text(
                                          "edited ",
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontStyle: FontStyle.italic,
                                            color: isMe
                                                ? Colors.white60
                                                : Colors.grey,
                                          ),
                                        ),
                                      ],
                                      Text(
                                        DateTimeHelper.formatTime(
                                          message.createdAt,
                                        ),
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: isMe
                                              ? Colors.white70
                                              : Colors.grey,
                                        ),
                                      ),
                                      if (isMe) ...[
                                        const SizedBox(width: 4),
                                        if (message.isSending) ...[
                                          const SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.6,
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ] else if (message.isFailed) ...[
                                          const Icon(
                                            Icons.error_outline_rounded,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        ] else ...[
                                          Icon(
                                            message.isRead
                                                ? Icons.done_all_rounded
                                                : Icons.done_rounded,
                                            size: 14,
                                            color: message.isRead
                                                ? const Color(0xFF7DD3FC)
                                                : Colors.white70,
                                          ),
                                          if (message.isRead &&
                                              message.id ==
                                                  latestReadOutgoingId) ...[
                                            const SizedBox(width: 3),
                                            const Text(
                                              'Seen',
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFFE0F2FE),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    ),
                    if (!isMe &&
                        message.metadata?.buttons != null &&
                        message.metadata!.buttons!.isNotEmpty &&
                        !_handledSecurityAlertIds.contains(message.id))
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: bubbleMaxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final row in message.metadata!.buttons!)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    children: [
                                      for (var i = 0; i < row.length; i++) ...[
                                        if (i > 0) const SizedBox(width: 6),
                                        Expanded(
                                          child: OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.pinkAccent,
                                              side: BorderSide(
                                                color: Colors.pinkAccent
                                                    .withValues(alpha: 0.45),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 8,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            onPressed: () async {
                                              final btn = row[i];
                                              final cb =
                                                  btn.callbackData.trim();
                                              if (cb.startsWith(
                                                'confirm_login:',
                                              )) {
                                                setState(() {
                                                  _handledSecurityAlertIds
                                                      .add(message.id);
                                                });
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Confirmed — this login was you',
                                                    ),
                                                    backgroundColor:
                                                        Colors.green,
                                                    behavior: SnackBarBehavior
                                                        .floating,
                                                  ),
                                                );
                                                return;
                                              }
                                              if (cb.startsWith(
                                                'revoke_session:',
                                              )) {
                                                final sid = cb
                                                    .substring(
                                                      'revoke_session:'.length,
                                                    )
                                                    .trim();
                                                if (sid.isEmpty) return;
                                                final confirmed =
                                                    await showDialog<bool>(
                                                  context: context,
                                                  builder: (ctx) => AlertDialog(
                                                    title: const Text(
                                                      'Terminate this session?',
                                                    ),
                                                    content: const Text(
                                                      'This device will be signed out of your account immediately.',
                                                    ),
                                                    actions: [
                                                      TextButton(
                                                        onPressed: () =>
                                                            Navigator.pop(
                                                          ctx,
                                                          false,
                                                        ),
                                                        child: const Text(
                                                          'Cancel',
                                                        ),
                                                      ),
                                                      FilledButton(
                                                        style: FilledButton
                                                            .styleFrom(
                                                          backgroundColor:
                                                              Colors.redAccent,
                                                        ),
                                                        onPressed: () =>
                                                            Navigator.pop(
                                                          ctx,
                                                          true,
                                                        ),
                                                        child: const Text(
                                                          'Revoke Session',
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                                if (confirmed != true ||
                                                    !context.mounted) {
                                                  return;
                                                }
                                                final res = await authProvider
                                                    .revokeDeviceSession(sid);
                                                if (!context.mounted) return;
                                                if (res.ok) {
                                                  setState(() {
                                                    _handledSecurityAlertIds
                                                        .add(message.id);
                                                  });
                                                }
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      res.ok
                                                          ? 'Session terminated. That device has been signed out.'
                                                          : (res.error ??
                                                              'Could not revoke session.'),
                                                    ),
                                                    backgroundColor: res.ok
                                                        ? Colors.green
                                                        : Colors.redAccent,
                                                    behavior: SnackBarBehavior
                                                        .floating,
                                                  ),
                                                );
                                                return;
                                              }
                                              convoProvider.sendMessage(
                                                authProvider,
                                                message.conversationId,
                                                btn.text,
                                                type: MessageType.TEXT,
                                                callbackData: btn.callbackData,
                                              );
                                            },
                                            child: Text(
                                              row[i].text,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (isMe && message.isFailed) ...[
                      Padding(
                        padding: const EdgeInsets.only(right: 4, bottom: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => convoProvider.retrySendMessage(
                                  authProvider,
                                  message.id,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent.withValues(
                                      alpha: 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.refresh_rounded,
                                        size: 13,
                                        color: Colors.redAccent,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          (message.sendError != null &&
                                                  message.sendError!
                                                      .trim()
                                                      .isNotEmpty)
                                              ? '${message.sendError!.trim()} • Tap to retry'
                                              : 'Not sent • Tap to retry',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.redAccent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => convoProvider.removeFailedMessage(
                                message.id,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(3),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
              }

              if (firstUnreadId != null && message.id == firstUnreadId) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildUnreadDivider(context, unreadCount),
                    messageWidget,
                  ],
                );
              }
              return messageWidget;
                },
              );
            },
          );
          final showStorageError = convoProvider.e2eeKeyStorageError;
          final showLockedBanner =
              hasLockedIncoming && !_dismissedLockedKeyBanner;
          if (!showStorageError && !showLockedBanner) {
            return listView;
          }
          return Column(
            children: [
              if (showStorageError)
                _buildKeyStorageErrorBanner(
                  context,
                  authProvider,
                  convoProvider,
                ),
              if (showLockedBanner)
                _buildLockedKeyBanner(context, authProvider, convoProvider),
              Expanded(child: listView),
            ],
          );
        },
      ),
    );
  }
}
