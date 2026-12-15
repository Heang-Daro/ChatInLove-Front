import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import '../../service/BotService.dart';
import '../../service/CallOverlayController.dart';
import '../../service/PresenceService.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/BotBadge.dart';
import '../../util/conversation_permission_policy.dart';
import 'ConversationDetailPage.dart';

class ConversationHeader extends StatelessWidget implements PreferredSizeWidget {
  final String conversationId;
  final String chatName;
  final IconData avatar;
  final bool isGroup;

  const ConversationHeader({
    super.key,
    required this.conversationId,
    required this.chatName,
    required this.avatar,
    required this.isGroup,
  });

  void _navigateToInfo(BuildContext context) {
    ConversationDetailPage.navigate(
      context,
      conversationId: conversationId,
      chatName: chatName,
      avatar: avatar,
      isGroup: isGroup,
    );
  }

  bool _canStartCalls(BuildContext context) {
    final convos = context.read<ConversationProvider>();
    final conv = convos.findConversation(conversationId);
    final uid = context.read<AuthProvider>().currentUserId?.trim() ?? '';
    return ConversationPermissionPolicy.resolve(conv, currentUserId: uid)
        .canStartCalls;
  }

  void _showRenameDialog(BuildContext context, String currentTitle) {
    if (isGroup) {
      final convos = context.read<ConversationProvider>();
      final uid = context.read<AuthProvider>().currentUserId?.trim() ?? '';
      final conv = convos.conversations
          .where((c) => c.id == conversationId)
          .firstOrNull;
      final me = conv?.members
          .where((m) => m.userId == uid && m.leftAt == null)
          .firstOrNull;
      if (me != null && !me.permissions.canEditGroupInfo) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('You do not have permission to edit group info'),
          ),
        );
        return;
      }
    }
    final controller = TextEditingController(text: currentTitle);

    AnimatedDialog.show(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, color: Colors.pinkAccent),
            SizedBox(width: 8),
            Text("Edit Conversation Title"),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: "Enter title...",
            filled: true,
            fillColor: Colors.pink.withValues(alpha: 0.05),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.pinkAccent, width: 1.5),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.pinkAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              final newTitle = controller.text.trim();
              if (newTitle.isEmpty) return;
              Navigator.pop(ctx);

              final authProvider = context.read<AuthProvider>();
              final convoProvider = context.read<ConversationProvider>();
              final success = await convoProvider.updateConversation(
                authProvider,
                conversationId,
                name: newTitle,
              );

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(success ? "Title updated" : "Failed to update title"),
                    backgroundColor: success ? Colors.pinkAccent : Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildSubtitle(
    BuildContext context,
    ConversationProvider convoProvider,
    ConversationResponse? currentConvo,
    AuthProvider authProvider,
  ) {
    final typingUser = convoProvider.activeTypingUser;
    if (typingUser != null && typingUser.isNotEmpty) {
      return Text(
        "$typingUser is typing...",
        style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold),
      );
    }

    if (isGroup) {
      return const Text(
        "Tap for group info & members",
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: Colors.white70),
      );
    }

    if (currentConvo != null && authProvider.currentUserId != null) {
      final currentUserId = authProvider.currentUserId!.trim();
      final other = currentConvo.members
          .where((m) => m.userId.trim() != currentUserId && m.leftAt == null)
          .firstOrNull;

      if (other != null) {
        final isOnline = PresenceService().isOnline(other.userId);
        if (isOnline) {
          return const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, color: Colors.greenAccent, size: 8),
              SizedBox(width: 4),
              Text("Online", style: TextStyle(fontSize: 11, color: Colors.white)),
            ],
          );
        } else {
          final label = PresenceService().lastSeenLabel(other.userId);
          return Text(
            label.isNotEmpty ? label : "Tap for contact info",
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          );
        }
      }
    }

    return const Text(
      "Tap for contact info",
      style: TextStyle(fontSize: 11, color: Colors.white70),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.read<AuthProvider>();

    return Consumer<ConversationProvider>(
      builder: (context, convoProvider, _) {
        final currentConvo = convoProvider.findConversation(conversationId);
        final myId = authProvider.currentUserId?.trim() ?? '';
        final peerMember = (!isGroup && currentConvo != null)
            ? currentConvo.members
                .where((m) => m.userId.trim() != myId && m.leftAt == null)
                .firstOrNull
            : null;
        final convoName = currentConvo?.name?.trim() ?? '';
        final hasDistinctConvoName = convoName.isNotEmpty &&
            (peerMember == null || convoName != peerMember.username.trim());
        final displayTitle = !isGroup
            ? (hasDistinctConvoName
                ? convoName
                : (peerMember?.effectiveName ?? chatName))
            : (convoName.isNotEmpty ? convoName : chatName);

        final activeGroupCall = isGroup
            ? convoProvider.activeGroupCalls.values
                .where((c) => c.conversationId == conversationId)
                .firstOrNull
            : null;

        String? profileImageUrl;
        if (isGroup) {
          final groupUrl = convoProvider.groupAvatarUrlFor(currentConvo);
          if (groupUrl != null && groupUrl.isNotEmpty) {
            profileImageUrl = resolveFileUrl(groupUrl);
          }
        } else if (currentConvo != null && authProvider.currentUserId != null) {
          final currentUserId = authProvider.currentUserId!.trim();
          final other = currentConvo.members
              .where((m) => m.userId.trim() != currentUserId && m.leftAt == null)
              .firstOrNull;
          final url = other?.profileImageUrl?.trim();
          if (url != null && url.isNotEmpty) {
            profileImageUrl = resolveFileUrl(url);
          }
        }

        return ListenableBuilder(
          listenable: Listenable.merge([
            PresenceService(),
            BotService.botNamesVersion,
          ]),
          builder: (context, _) {
            final cachedBotTitle = (!isGroup &&
                    peerMember != null &&
                    peerMember.isBot)
                ? BotService.cachedBotName(
                    userId: peerMember.userId,
                    username: peerMember.username,
                  )
                : null;
            final headerTitle =
                (cachedBotTitle != null && cachedBotTitle.isNotEmpty)
                    ? cachedBotTitle
                    : displayTitle;
            return AppBar(
              backgroundColor: Colors.pinkAccent,
              title: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _navigateToInfo(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: Colors.white,
                        radius: 18,
                        child: profileImageUrl != null
                            ? ClipOval(
                                child: Image.network(
                                  profileImageUrl,
                                  width: 36,
                                  height: 36,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      (currentConvo?.permissions.isOfficial ==
                                              true)
                                          ? ClipOval(
                                              child: Image.asset(
                                                'assets/icon/app_icon.png',
                                                width: 36,
                                                height: 36,
                                                fit: BoxFit.cover,
                                              ),
                                            )
                                          : Icon(
                                              avatar,
                                              color: Colors.pinkAccent,
                                              size: 20,
                                            ),
                                ),
                              )
                            : (currentConvo?.permissions.isOfficial == true)
                                ? ClipOval(
                                    child: Image.asset(
                                      'assets/icon/app_icon.png',
                                      width: 36,
                                      height: 36,
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                : Icon(
                                    avatar,
                                    color: Colors.pinkAccent,
                                    size: 20,
                                  ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    headerTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                if (!isGroup &&
                                    currentConvo != null &&
                                    (currentConvo.permissions.isOfficial ||
                                        currentConvo.members.any(
                                          (m) =>
                                              m.userId !=
                                                  (authProvider.currentUserId ??
                                                          '')
                                                      .trim() &&
                                              isOfficialSystemAccount(
                                                m.username,
                                                displayName: headerTitle,
                                                isBot: m.isBot,
                                              ),
                                        )))
                                  const OfficialVerifiedBadge(
                                    onDarkBackground: true,
                                  )
                                else ...[
                                  if (!isGroup &&
                                      currentConvo != null &&
                                      (currentConvo.permissions.isVerified ||
                                          currentConvo.members.any(
                                            (m) =>
                                                m.userId !=
                                                    (authProvider
                                                                .currentUserId ??
                                                            '')
                                                        .trim() &&
                                                m.isVerified,
                                          )))
                                    const VerifiedBadge(
                                      onDarkBackground: true,
                                    ),
                                  if (!isGroup &&
                                      currentConvo != null &&
                                      currentConvo.members.any((m) => m.isBot))
                                    Container(
                                      margin: const EdgeInsets.only(left: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.24),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'BOT',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ],
                            ),
                            _buildSubtitle(context, convoProvider, currentConvo, authProvider),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                if (activeGroupCall != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Center(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        onPressed: () => _startCall(
                          context,
                          video: activeGroupCall.isVideo,
                        ),
                        icon: Icon(
                          activeGroupCall.isVideo
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                          size: 16,
                        ),
                        label: const Text(
                          'Join',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (context) {
                      if (!_canStartCalls(context)) {
                        return const SizedBox.shrink();
                      }
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: isGroup ? 'Group voice call' : 'Voice call',
                            icon: const Icon(Icons.call, color: Colors.white),
                            onPressed: () => _startCall(context, video: false),
                          ),
                          IconButton(
                            tooltip:
                                isGroup ? 'Group video call' : 'Video call',
                            icon: const Icon(
                              Icons.videocam_outlined,
                              color: Colors.white,
                            ),
                            onPressed: () => _startCall(context, video: true),
                          ),
                        ],
                      );
                    },
                  ),
                const SizedBox(width: 4),
              ],
            );
          },
        );
      },
    );
  }

  void _startCall(BuildContext context, {required bool video}) {
    if (!_canStartCalls(context)) return;
    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    final currentUserId = auth.currentUserId ?? '';

    final conv = convos.findConversation(conversationId);
    if (conv == null) return;

    if (isGroup) {
      final activeCall = convos.activeGroupCalls.values
          .where((c) => c.conversationId == conversationId)
          .firstOrNull;

      if (activeCall != null) {
        final callerMember = conv.members
            .where((m) => m.userId == activeCall.callerUserId)
            .firstOrNull;

        CallOverlayController.showGroupCall(
          context: context,
          conversationId: conversationId,
          groupName: conv.name?.isNotEmpty == true ? conv.name! : chatName,
          isVideo: video,
          localUserId: currentUserId,
          callerUserId: activeCall.callerUserId,
          callerUsername: callerMember?.username ?? activeCall.callerUserId,
          callSessionId: activeCall.callSessionId,
        );
        return;
      }

      final memberUserIds = conv.members
          .where((m) => m.userId != currentUserId && m.leftAt == null)
          .map((m) => m.userId)
          .toList();

      CallOverlayController.showGroupCall(
        context: context,
        conversationId: conversationId,
        groupName: conv.name?.isNotEmpty == true ? conv.name! : chatName,
        isVideo: video,
        localUserId: currentUserId,
        memberUserIds: memberUserIds,
      );
    } else {
      final other = conv.members
          .where((m) => m.userId != currentUserId && m.leftAt == null)
          .firstOrNull;
      if (other == null) return;

      CallOverlayController.showCall(
        context: context,
        remoteUserId: other.userId,
        remoteName: other.username,
        conversationId: conversationId,
        isVideo: video,
        signalingService: convos.callSignaling,
      );
    }
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
