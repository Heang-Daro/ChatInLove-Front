import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/model/Response/BotResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import '../../model/emun/ConversationStatus.dart';
import '../../model/emun/ConversationType.dart';
import '../../service/BotService.dart';
import '../../service/ChatAppearanceService.dart';
import '../../service/background/background_style_registry.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/BotBadge.dart';
import '../ConversationPage.dart';
import '../message/ConversationTile.dart';
import 'group.dart';
import 'private.dart';

class AllChat extends StatefulWidget {
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;
  final String? selectedConversationId;
  final String searchQuery;
  final bool isWideLayout;

  const AllChat({
    super.key,
    this.onSelectDesktopChat,
    this.selectedConversationId,
    this.searchQuery = '',
    this.isWideLayout = false,
  });

  @override
  State<AllChat> createState() => _AllChatState();
}

class _AllChatState extends State<AllChat> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchConversations();
      _initWebSocket();
    });

    _scrollController.addListener(_onScroll);
  }

  void _fetchConversations() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    Provider.of<ConversationProvider>(context, listen: false)
        .fetchConversations(authProvider);
  }

  void _initWebSocket() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final conversationProvider =
        Provider.of<ConversationProvider>(context, listen: false);

    conversationProvider.initSocket(authProvider);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _loadMoreConversations();
    }
  }

  void _loadMoreConversations() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    Provider.of<ConversationProvider>(context, listen: false)
        .loadMoreConversations(authProvider);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildFilterBar(LanguageProvider lang) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: AnimatedBuilder(
        animation: _tabController.animation ?? _tabController,
        builder: (context, child) {
          final double value =
              _tabController.animation?.value ?? _tabController.index.toDouble();

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterPill(
                  label: lang.tr('tab_all'),
                  index: 0,
                  animValue: value,
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: lang.tr('tab_private'),
                  index: 1,
                  animValue: value,
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: lang.tr('tab_groups'),
                  index: 2,
                  animValue: value,
                ),
                const SizedBox(width: 8),
                _buildFilterPill(
                  label: lang.tr('tab_bots'),
                  index: 3,
                  animValue: value,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFilterPill({
    required String label,
    required int index,
    required double animValue,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final double selection = (1.0 - (animValue - index).abs()).clamp(0.0, 1.0);

    final Color bgColor = Color.lerp(
      isDark ? colors.surfaceContainerHigh : const Color(0xFFEEEEEE),
      isDark
          ? Colors.pinkAccent.withValues(alpha: 0.22)
          : const Color(0xFFFCE8EF),
      selection,
    )!;

    final Color textColor = Color.lerp(
      colors.onSurfaceVariant,
      Colors.pinkAccent,
      selection,
    )!;

    return GestureDetector(
      onTap: () {
        _tabController.animateTo(
          index,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: textColor,
            fontWeight: selection > 0.5 ? FontWeight.bold : FontWeight.w600,
            fontSize: 13.5,
            height: 1.3,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();

    return Consumer<ConversationProvider>(
      builder: (context, conversationProvider, child) {
        final currentUserId =
            context.watch<AuthProvider>().currentUserId ?? "";

        final q = widget.searchQuery.trim().toLowerCase();
        bool matchesQuery(ConversationResponse c) {
          if (q.isEmpty) return true;
          final name = (c.name ?? '').toLowerCase();
          if (name.contains(q)) return true;
          return c.members.any(
            (p) =>
                p.userId != currentUserId &&
                p.username.toLowerCase().contains(q),
          );
        }

        final allConversations = conversationProvider.conversations
            .where((c) => c.status != ConversationStatus.PENDING)
            .where(matchesQuery)
            .toList();

        final botChats = allConversations
            .where(
              (c) =>
                  c.permissions.isBotConversation ||
                  c.members.any((m) => m.isBot),
            )
            .toList();
        final privateChats = allConversations
            .where((c) => c.type == ConversationType.PRIVATE)
            .toList();
        final groupChats = allConversations
            .where((c) => c.type == ConversationType.GROUP)
            .toList();

        final mainContent = Stack(
          children: [
            // Tab Content Views with Smooth Bouncing Scroll Physics
            Positioned.fill(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.vertical &&
                      notification.metrics.maxScrollExtent > 0 &&
                      notification.metrics.pixels >=
                          notification.metrics.maxScrollExtent - 200) {
                    _loadMoreConversations();
                  }
                  return false;
                },
                child: TabBarView(
                  controller: _tabController,
                  physics: const BouncingScrollPhysics(),
                  children: [
                    _AllChatListView(
                      chats: allConversations,
                      isLoading: conversationProvider.isLoading,
                      isLoadingMore:
                          conversationProvider.isLoadingMoreConversations,
                      scrollController: _scrollController,
                      currentUserId: currentUserId,
                      onRefresh: () async => _fetchConversations(),
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                      selectedConversationId: widget.selectedConversationId,
                      isWideLayout: widget.isWideLayout,
                    ),
                    PrivateChat(
                      chats: privateChats,
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                    ),
                    GroupChat(
                      chats: groupChats,
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                    ),
                    _BotChatListView(
                      chats: botChats,
                      isLoading: conversationProvider.isLoading,
                      currentUserId: currentUserId,
                      onRefresh: () async => _fetchConversations(),
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                      selectedConversationId: widget.selectedConversationId,
                      isWideLayout: widget.isWideLayout,
                      emptyLabel: lang.tr('no_bot_chats'),
                    ),
                  ],
                ),
              ),
            ),

            // Floating Filter Pills directly over scrolling list (no card backdrop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildFilterBar(lang),
                  if (conversationProvider.showingCachedData)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      color: Colors.pinkAccent.withValues(alpha: 0.08),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.pinkAccent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "Showing saved messages — syncing…",
                              style: TextStyle(
                                color: Colors.grey.shade700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );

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
                      child: widget.isWideLayout
                          ? ColoredBox(
                              color: Theme.of(context).scaffoldBackgroundColor,
                              child: Opacity(
                                opacity: 0.75,
                                child: activeStyle.buildBackgroundLayer(
                                  context,
                                  customColor: customColor,
                                ),
                              ),
                            )
                          : activeStyle.buildBackgroundLayer(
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

class _BotChatListView extends StatefulWidget {
  final List<ConversationResponse> chats;
  final bool isLoading;
  final String currentUserId;
  final Future<void> Function() onRefresh;
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;
  final String? selectedConversationId;
  final bool isWideLayout;
  final String emptyLabel;

  const _BotChatListView({
    required this.chats,
    required this.isLoading,
    required this.currentUserId,
    required this.onRefresh,
    this.onSelectDesktopChat,
    this.selectedConversationId,
    this.isWideLayout = false,
    required this.emptyLabel,
  });

  @override
  State<_BotChatListView> createState() => _BotChatListViewState();
}

class _BotChatListViewState extends State<_BotChatListView> {
  List<BotResponse> _featuredBots = const [];
  bool _loadingFeatured = false;
  String? _openingBotId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFeaturedBots());
  }

  Future<void> _loadFeaturedBots() async {
    if (!mounted || _loadingFeatured) return;
    setState(() => _loadingFeatured = true);
    try {
      final auth = context.read<AuthProvider>();
      final bots = await BotService.fetchFeaturedBots(auth);
      if (mounted) {
        setState(() => _featuredBots = bots);
      }
    } catch (_) {
      // Non-fatal: keep existing bot conversations usable.
    } finally {
      if (mounted) setState(() => _loadingFeatured = false);
    }
  }

  Future<void> _handleRefresh() async {
    await Future.wait([
      widget.onRefresh(),
      _loadFeaturedBots(),
    ]);
  }

  Future<void> _openFeaturedBot(BotResponse bot) async {
    final botUserId = bot.botUserId.trim();
    if (botUserId.isEmpty || _openingBotId != null) return;

    final displayName =
        bot.name.trim().isNotEmpty ? bot.name.trim() : '@${bot.username}';

    // Reuse existing conversation if already present.
    for (final chat in widget.chats) {
      if (chat.type == ConversationType.PRIVATE &&
          chat.members.any((m) => m.userId == botUserId)) {
        if (widget.isWideLayout && widget.onSelectDesktopChat != null) {
          widget.onSelectDesktopChat!(
            chat.id,
            displayName,
            Icons.smart_toy_rounded,
            false,
          );
          return;
        }
        Navigator.push(
          context,
          AnimatedPageRoute(
            page: ConversationPage(
              conversationId: chat.id,
              chatName: displayName,
              avatar: Icons.smart_toy_rounded,
              isGroup: false,
            ),
          ),
        );
        return;
      }
    }

    setState(() => _openingBotId = bot.id);
    try {
      final auth = context.read<AuthProvider>();
      final convoProvider = context.read<ConversationProvider>();
      final created =
          await convoProvider.createPrivateConversation(auth, botUserId);
      if (!mounted || created == null) return;
      if (widget.isWideLayout && widget.onSelectDesktopChat != null) {
        widget.onSelectDesktopChat!(
          created.id,
          displayName,
          Icons.smart_toy_rounded,
          false,
        );
        return;
      }
      Navigator.push(
        context,
        AnimatedPageRoute(
          page: ConversationPage(
            conversationId: created.id,
            chatName: displayName,
            avatar: Icons.smart_toy_rounded,
            isGroup: false,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingBotId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading && widget.chats.isEmpty && _featuredBots.isEmpty) {
      return const ConversationListSkeleton();
    }

    if (widget.chats.isEmpty && _featuredBots.isEmpty && !_loadingFeatured) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.smart_toy_outlined, size: 60, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              widget.emptyLabel,
              style: const TextStyle(color: Colors.grey, fontSize: 16),
            ),
          ],
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    return RefreshIndicator(
      color: Colors.pinkAccent,
      onRefresh: _handleRefresh,
      child: ListView(
        key: const PageStorageKey('bot_chats_list'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(8, 56, 8, 100),
        children: [
          if (_featuredBots.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Text(
                'Featured Bots',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            ..._featuredBots.map((bot) {
              final displayName = bot.name.trim().isNotEmpty
                  ? bot.name.trim()
                  : '@${bot.username}';
              final subtitle = bot.description?.trim().isNotEmpty == true
                  ? bot.description!.trim()
                  : '@${bot.username}';
              final isOpening = _openingBotId == bot.id;
              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: BotAvatar(
                  profileImageUrl: bot.profileImageUrl,
                  radius: 22,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (bot.isVerified) const VerifiedBadge(),
                    const BotBadge(),
                  ],
                ),
                subtitle: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                trailing: isOpening
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                onTap: bot.botUserId.trim().isNotEmpty
                    ? () => _openFeaturedBot(bot)
                    : null,
              );
            }),
            if (widget.chats.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Text(
                  'Conversations',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
          ],
          ...widget.chats.map(
            (chat) => ConversationTile(
              chat: chat,
              currentUserId: widget.currentUserId,
              onSelectChat: widget.onSelectDesktopChat,
              selected:
                  widget.isWideLayout && widget.selectedConversationId == chat.id,
            ),
          ),
        ],
      ),
    );
  }
}

class _AllChatListView extends StatefulWidget {
  final List<ConversationResponse> chats;
  final bool isLoading;
  final bool isLoadingMore;
  final ScrollController scrollController;
  final String currentUserId;
  final Future<void> Function() onRefresh;
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;
  final String? selectedConversationId;
  final bool isWideLayout;

  const _AllChatListView({
    required this.chats,
    required this.isLoading,
    required this.isLoadingMore,
    required this.scrollController,
    required this.currentUserId,
    required this.onRefresh,
    this.onSelectDesktopChat,
    this.selectedConversationId,
    this.isWideLayout = false,
  });

  @override
  State<_AllChatListView> createState() => _AllChatListViewState();
}

class _AllChatListViewState extends State<_AllChatListView>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (widget.isLoading && widget.chats.isEmpty) {
      return const ConversationListSkeleton();
    }

    if (widget.chats.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline_rounded, size: 60, color: Colors.grey),
            SizedBox(height: 12),
            Text(
              "No chats available",
              style: TextStyle(color: Colors.grey, fontSize: 16),
            ),
            SizedBox(height: 4),
            Text(
              "Start a conversation to see it here",
              style: TextStyle(color: Colors.pinkAccent, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: Colors.pinkAccent,
      onRefresh: widget.onRefresh,
      child: ListView.builder(
        key: const PageStorageKey('all_chats_list'),
        controller: widget.scrollController,
        physics:
            const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(8, 56, 8, 4),
        itemCount:
            widget.chats.length + (widget.isLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == widget.chats.length) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(12.0),
                child: CircularProgressIndicator(color: Colors.pinkAccent),
              ),
            );
          }

          final chat = widget.chats[index];
          return ConversationTile(
            chat: chat,
            currentUserId: widget.currentUserId,
            onSelectChat: widget.onSelectDesktopChat,
            selected: widget.isWideLayout &&
                widget.selectedConversationId == chat.id,
          );
        },
      ),
    );
  }
}
