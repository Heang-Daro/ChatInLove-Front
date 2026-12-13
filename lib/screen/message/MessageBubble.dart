import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';
import 'package:love_in_chat/util/responsive_breakpoints.dart';
import '../UserProfileScreen.dart';
import 'ImageMessageBubble.dart';
import 'VideoMessageBubble.dart';

class MessageBubble extends StatelessWidget {
  final MessageResponse message;
  final bool isMe;
  final String? senderAvatarUrl;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.senderAvatarUrl,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final timeString = DateTimeHelper.formatTime(message.createdAt);
    final url = senderAvatarUrl?.trim();
    final hasUrl = url != null && url.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
        child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Facebook Messenger style: Show sender avatar for incoming messages
          if (!isMe) ...[
            GestureDetector(
              onTap: () {
                final user = UserResponse(
                  id: message.senderId,
                  username: message.senderUsername,
                  email: '',
                  profileImageUrl: senderAvatarUrl,
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => UserProfileScreen.visitor(user: user),
                  ),
                );
              },
              child: CircleAvatar(
                radius: 14,
                backgroundColor: Colors.pink.shade100,
                child: hasUrl
                    ? ClipOval(
                        child: Image.network(
                          resolveFileUrl(url),
                          width: 28,
                          height: 28,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Text(
                            message.senderUsername.isNotEmpty
                                ? message.senderUsername[0].toUpperCase()
                                : "?",
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.pinkAccent,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        message.senderUsername.isNotEmpty
                            ? message.senderUsername[0].toUpperCase()
                            : "?",
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.pinkAccent,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 8),
          ],

          // Facebook Messenger Bubble Container
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              constraints: BoxConstraints(
                maxWidth: ResponsiveBreakpoints.getMessageMaxWidth(
                  context,
                  availableWidth: constraints.maxWidth,
                ),
              ),
              decoration: BoxDecoration(
                // Facebook Messenger Gradient for Sent Messages
                gradient: isMe
                    ? const LinearGradient(
                        colors: [Color(0xFFFF007A), Color(0xFF9E00FF)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: isMe
                    ? null
                    : (isDark
                          ? const Color(0xFF3E4042)
                          : const Color(0xFFE4E6EB)),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(20),
                  topRight: const Radius.circular(20),
                  bottomLeft: Radius.circular(isMe ? 20 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 20),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildQuotedReply(context, isDark),
                  _buildContent(context, isDark),
                  _buildReactions(context, isDark),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timeString,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: isMe
                              ? Colors.white70
                              : (isDark
                                    ? Colors.grey.shade400
                                    : Colors.grey.shade600),
                        ),
                      ),
                      if (isMe) ...[
                        const SizedBox(width: 4),
                        Icon(
                          message.isRead
                              ? Icons.check_circle
                              : Icons.check_circle_outline,
                          size: 11,
                          color: Colors.white70,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildQuotedReply(BuildContext context, bool isDark) {
    final reply = message.replyToMessage;
    if (reply == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.black.withValues(alpha: 0.18)
            : (isDark ? Colors.black26 : Colors.white60),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(
            color: isMe ? Colors.white : Colors.pinkAccent,
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '@${reply.senderUsername}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isMe ? Colors.white : Colors.pinkAccent,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            reply.content,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: isMe ? Colors.white70 : (isDark ? Colors.grey.shade300 : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReactions(BuildContext context, bool isDark) {
    final reactions = message.reactions;
    if (reactions == null || reactions.isEmpty) return const SizedBox.shrink();

    final Map<String, List<String>> counts = {};
    for (final r in reactions) {
      counts.putIfAbsent(r.emoji, () => []).add(r.userId);
    }

    final auth = Provider.of<AuthProvider>(context, listen: false);
    final currentUserId = auth.currentUserId ?? '';

    return Padding(
      padding: const EdgeInsets.only(top: 4),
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
            onTap: () {
              final convo = Provider.of<ConversationProvider>(context, listen: false);
              convo.toggleReaction(auth, message.id, emoji);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: reactedByMe
                    ? (isMe ? Colors.white.withValues(alpha: 0.3) : Colors.pinkAccent.withValues(alpha: 0.2))
                    : (isMe ? Colors.black.withValues(alpha: 0.15) : (isDark ? Colors.grey.shade800 : Colors.grey.shade300)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: reactedByMe
                      ? (isMe ? Colors.white : Colors.pinkAccent)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 12)),
                  if (count > 1) ...[
                    const SizedBox(width: 3),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isMe ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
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

  Widget _buildContent(BuildContext context, bool isDark) {
    final Color textColor = isMe
        ? Colors.white
        : (isDark ? Colors.white : Colors.black87);

    switch (message.type) {
      case MessageType.IMAGE:
        return ImageMessageBubble(message: message, isMe: isMe);

      case MessageType.VOICE:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_circle_fill, color: textColor, size: 28),
            const SizedBox(width: 8),
            Text(
              "Voice Note",
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
          ],
        );

      case MessageType.VIDEO:
        return VideoMessageBubble(
          videoUrl: message.mediaUrl,
          message: message,
          isMe: isMe,
        );

      case MessageType.FILE:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file, color: textColor, size: 24),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message.content.split('/').last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );

      case MessageType.LIVE_LOCATION:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.share_location_rounded, color: textColor, size: 22),
            const SizedBox(width: 8),
            Text(
              "Live Location",
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
          ],
        );

      case MessageType.TEXT:
      default:
        return Text(
          message.displayContent,
          style: TextStyle(color: textColor, fontSize: 14.5),
        );
    }
  }
}
