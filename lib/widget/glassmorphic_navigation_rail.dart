import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/screen/ChatSearchDelegate.dart';
import 'package:love_in_chat/util/WelcomeBackground.dart';

class GlassmorphicNavigationRail extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const GlassmorphicNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final auth = context.watch<AuthProvider>();
    final convo = context.watch<ConversationProvider>();

    final unreadChats = convo.unreadConversationCount(auth.currentUserId);
    final unreadRequests = convo.incomingRequests.length;

    final destinations = [
      _RailItem(
        index: 0,
        label: lang.tr('nav_chats'),
        icon: Icons.wechat_outlined,
        activeIcon: Icons.wechat,
        badgeCount: unreadChats,
      ),
      _RailItem(
        index: 1,
        label: lang.tr('nav_requests'),
        icon: Icons.message_outlined,
        activeIcon: Icons.message,
        badgeCount: unreadRequests,
      ),
      _RailItem(
        index: 2,
        label: lang.tr('nav_profile'),
        icon: Icons.person_outline,
        activeIcon: Icons.person,
      ),
      _RailItem(
        index: -1,
        label: lang.tr('find_someone_to_chat'),
        icon: Icons.person_search_outlined,
        activeIcon: Icons.person_search_rounded,
        isSearch: true,
      ),
      _RailItem(
        index: 3,
        label: lang.tr('nav_settings'),
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings,
      ),
    ];

    return Container(
      width: 72,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        border: Border(
          right: BorderSide(
            color: Colors.white.withValues(alpha: 0.35),
            width: 1.2,
          ),
        ),
      ),
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => onDestinationSelected(0),
                  borderRadius: BorderRadius.circular(24),
                  child: const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: PulsingHeartLogo(size: 38),
                  ),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: Column(
                    children: destinations.map((item) {
                      final selected = !item.isSearch && selectedIndex == item.index;
                      return Tooltip(
                        message: item.label,
                        child: InkWell(
                          onTap: () {
                            if (item.isSearch) {
                              showSearch(
                                context: context,
                                delegate: ChatSearchDelegate(lang: lang),
                              );
                            } else {
                              onDestinationSelected(item.index);
                            }
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: selected
                                  ? Colors.pinkAccent.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                              border: selected
                                  ? Border.all(
                                      color: Colors.pinkAccent
                                          .withValues(alpha: 0.4),
                                      width: 1.2,
                                    )
                                  : null,
                            ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  selected ? item.activeIcon : item.icon,
                                  color: selected
                                      ? Colors.pinkAccent
                                      : Colors.pinkAccent.withValues(alpha: 0.7),
                                  size: 26,
                                ),
                                if (item.badgeCount > 0)
                                  Positioned(
                                    top: -4,
                                    right: -6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.pinkAccent,
                                        borderRadius:
                                            BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        '${item.badgeCount}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                if (auth.currentUser?.username != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Tooltip(
                      message: auth.currentUser?.username ?? '',
                      child: InkWell(
                        onTap: () => onDestinationSelected(2),
                        borderRadius: BorderRadius.circular(20),
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Colors.pinkAccent.withValues(alpha: 0.2),
                          child: Text(
                            (auth.currentUser?.username.isNotEmpty == true)
                                ? auth.currentUser!.username[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              color: Colors.pinkAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem {
  final int index;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badgeCount;
  final bool isSearch;

  const _RailItem({
    required this.index,
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badgeCount = 0,
    this.isSearch = false,
  });
}
