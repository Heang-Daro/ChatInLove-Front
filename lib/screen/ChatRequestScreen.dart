import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/service/ChatAppearanceService.dart';
import 'package:love_in_chat/service/background/background_style_registry.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';

class ChatRequestScreen extends StatefulWidget {
  const ChatRequestScreen({super.key});

  @override
  State<ChatRequestScreen> createState() => _ChatRequestScreenState();
}

class _ChatRequestScreenState extends State<ChatRequestScreen> {
  final Set<String> _processing = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      context.read<ConversationProvider>().fetchPendingRequests(auth);
    });
  }

  Future<void> _accept(ConversationResponse request) async {
    setState(() => _processing.add(request.id));
    final auth = context.read<AuthProvider>();
    final ok = await context.read<ConversationProvider>().acceptRequest(
      auth,
      request.id,
    );
    if (!mounted) return;
    setState(() => _processing.remove(request.id));
    final lang = context.read<LanguageProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? lang.tr('request_accepted') : 'Could not accept request.',
        ),
        backgroundColor: ok ? Colors.green : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _reject(ConversationResponse request) async {
    setState(() => _processing.add(request.id));
    final auth = context.read<AuthProvider>();
    final ok = await context.read<ConversationProvider>().rejectRequest(
      auth,
      request.id,
    );
    if (!mounted) return;
    setState(() => _processing.remove(request.id));
    final lang = context.read<LanguageProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? lang.tr('request_declined') : 'Could not decline request.',
        ),
        backgroundColor: ok ? Colors.grey : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer2<AuthProvider, ConversationProvider>(
      builder: (context, auth, convo, _) {
        final requests = convo.incomingRequests;

        final Widget mainContent;

        if (convo.isLoading && requests.isEmpty) {
          mainContent = const Center(
            child: CircularProgressIndicator(color: Colors.pinkAccent),
          );
        } else if (requests.isEmpty) {
          mainContent = Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.mark_chat_unread_outlined,
                  size: 56,
                  color: colors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  lang.tr('no_pending_requests'),
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          );
        } else {
          mainContent = RefreshIndicator(
            color: Colors.pinkAccent,
            onRefresh: () async {
              await convo.fetchPendingRequests(auth);
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              itemCount: requests.length,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemBuilder: (context, index) {
                final request = requests[index];
                final processing = _processing.contains(request.id);

                final requesterMember = request.members
                    .where((m) => m.userId == request.requesterId)
                    .firstOrNull;
                final displayName =
                    requesterMember?.username ?? request.name ?? 'Unknown';
                final avatarUrl = requesterMember?.profileImageUrl?.trim();
                final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;

                final preview = request.lastMessage?.content.isNotEmpty == true
                    ? request.lastMessage!.previewText
                    : lang.tr('wants_to_chat');

                final timeAgo = request.createdAt == null
                    ? ''
                    : DateTimeHelper.formatTimeAgo(
                        request.createdAt,
                        datePattern: 'd/M/yyyy',
                      );

                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                    color: isDark
                        ? colors.surfaceContainer
                        : Colors.white.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.35),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor:
                              AppColors.primary.withValues(alpha: 0.14),
                          child: hasAvatar
                              ? ClipOval(
                                  child: Image.network(
                                    resolveFileUrl(avatarUrl),
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) => Text(
                                      displayName.isNotEmpty
                                          ? displayName[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  displayName.isNotEmpty
                                      ? displayName[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15.5,
                                        color: colors.onSurface,
                                        height: 1.3,
                                      ),
                                    ),
                                  ),
                                  if (timeAgo.isNotEmpty)
                                    Text(
                                      timeAgo,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                preview,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.onSurfaceVariant,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (processing)
                          const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.pinkAccent,
                            ),
                          )
                        else
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: lang.tr('accept'),
                                icon: const Icon(
                                  Icons.check_circle_rounded,
                                  color: Colors.green,
                                  size: 28,
                                ),
                                onPressed: () => _accept(request),
                              ),
                              IconButton(
                                tooltip: lang.tr('decline'),
                                icon: const Icon(
                                  Icons.cancel_rounded,
                                  color: Colors.redAccent,
                                  size: 28,
                                ),
                                onPressed: () => _reject(request),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        }

        // Wrap with selected active background style layer
        return ValueListenableBuilder<String>(
          valueListenable: ChatAppearanceService.homeBackgroundStyle,
          builder: (context, styleId, child) {
            final activeStyle = BackgroundStyleRegistry.findStyle(styleId);

            return ValueListenableBuilder<Color>(
              valueListenable: ChatAppearanceService.backgroundColor,
              builder: (context, customColor, _) {
                return Stack(
                  children: [
                    Positioned.fill(
                      child: activeStyle.buildBackgroundLayer(
                        context,
                        customColor: customColor,
                      ),
                    ),
                    Positioned.fill(child: mainContent),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
