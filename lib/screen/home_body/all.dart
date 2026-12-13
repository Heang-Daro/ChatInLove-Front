import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import '../../model/emun/ConversationStatus.dart';
import '../../model/emun/ConversationType.dart';
import '../../service/ChatAppearanceService.dart';
import '../../service/background/background_style_registry.dart';
import '../../util/AnimatedComponents.dart';
import '../message/ConversationTile.dart';
import 'group.dart';
import 'private.dart';

class AllChat extends StatefulWidget {
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;

  const AllChat({
    super.key,
    this.onSelectDesktopChat,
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
    _tabController = TabController(length: 3, vsync: this);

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

          return Row(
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
            ],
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
        final allConversations = conversationProvider.conversations
            .where((c) => c.status != ConversationStatus.PENDING)
            .toList();

        final privateChats = allConversations
            .where((c) => c.type == ConversationType.PRIVATE)
            .toList();
        final groupChats = allConversations
            .where((c) => c.type == ConversationType.GROUP)
            .toList();

        final currentUserId =
            context.watch<AuthProvider>().currentUserId ?? "";

        final mainContent = Column(
          children: [
            // Smooth Gliding Pill-Shaped Filter Bar
            _buildFilterBar(lang),

            // Small hint while the list comes from local cache
            if (conversationProvider.showingCachedData)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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

            // Tab Content Views with Smooth Bouncing Scroll Physics
            Expanded(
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
                    ),
                    PrivateChat(
                      chats: privateChats,
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                    ),
                    GroupChat(
                      chats: groupChats,
                      onSelectDesktopChat: widget.onSelectDesktopChat,
                    ),
                  ],
                ),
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

class _AllChatListView extends StatefulWidget {
  final List<ConversationResponse> chats;
  final bool isLoading;
  final bool isLoadingMore;
  final ScrollController scrollController;
  final String currentUserId;
  final Future<void> Function() onRefresh;
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;

  const _AllChatListView({
    required this.chats,
    required this.isLoading,
    required this.isLoadingMore,
    required this.scrollController,
    required this.currentUserId,
    required this.onRefresh,
    this.onSelectDesktopChat,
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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

          return ConversationTile(
            chat: widget.chats[index],
            currentUserId: widget.currentUserId,
            onSelectChat: widget.onSelectDesktopChat,
          );
        },
      ),
    );
  }
}
