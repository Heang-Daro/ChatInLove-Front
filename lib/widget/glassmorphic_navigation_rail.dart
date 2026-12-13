import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/screen/ChatSearchDelegate.dart';
import 'package:love_in_chat/screen/CreateGroupScreen.dart';
import 'package:love_in_chat/util/responsive_breakpoints.dart';

/// Vertical Navigation Rail for Tablet & PC wide layouts.
/// Reuses the exact same items, order, icons, Khmer labels, unread badges,
/// translucent pink glass background, and crisp white-pill active indicator
/// as [GlassmorphicBottomNavBar] on phone, plus Search & Create Group actions.
class GlassmorphicNavigationRail extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Color? activeBottomBarColor;

  const GlassmorphicNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.activeBottomBarColor,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final auth = context.watch<AuthProvider>();
    final convo = context.watch<ConversationProvider>();

    final colors = Theme.of(context).colorScheme;
    final Color solidThemeColor = activeBottomBarColor ?? colors.primary;
    final bool isDarkChrome =
        ThemeData.estimateBrightnessForColor(solidThemeColor) == Brightness.dark;
    final Color railChromeColor = solidThemeColor.withValues(
      alpha: isDarkChrome ? 0.88 : 0.92,
    );
    final Color railFg = isDarkChrome ? Colors.white : Colors.black87;

    final bool isExpanded = ResponsiveBreakpoints.isExpandedRail(context);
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
        action: _RailAction.search,
      ),
      _RailItem(
        index: -2,
        label: lang.tr('new_group'),
        icon: Icons.group_add_outlined,
        activeIcon: Icons.group_add_rounded,
        action: _RailAction.createGroup,
      ),
      _RailItem(
        index: 3,
        label: lang.tr('nav_settings'),
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings,
      ),
    ];

    return SizedBox(
      width: isExpanded
          ? ResponsiveBreakpoints.expandedNavRailWidth
          : ResponsiveBreakpoints.navRailWidth,
      height: double.infinity,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            decoration: BoxDecoration(
              color: railChromeColor,
              border: Border(
                right: BorderSide(
                  color: Colors.white.withValues(
                    alpha: isDarkChrome ? 0.16 : 0.45,
                  ),
                  width: 1.0,
                ),
              ),
            ),
            child: SafeArea(
            top: false,
            right: false,
            child: Column(
              children: [
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: isExpanded ? 12 : 8,
                    ),
                    child: Column(
                      children: destinations.map((item) {
                        final selected = item.action == _RailAction.navigate &&
                            selectedIndex == item.index;
                        final iconColor =
                            selected ? solidThemeColor : railFg;

                        final iconWidget = item.badgeCount > 0
                            ? Badge(
                                label: Text('${item.badgeCount}'),
                                backgroundColor:
                                    selected ? solidThemeColor : railFg,
                                textColor:
                                    selected ? Colors.white : solidThemeColor,
                                child: Icon(
                                  selected ? item.activeIcon : item.icon,
                                  color: iconColor,
                                  size: 22,
                                ),
                              )
                            : Icon(
                                selected ? item.activeIcon : item.icon,
                                color: iconColor,
                                size: 22,
                              );

                        final itemBody = AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(vertical: 5),
                          padding: EdgeInsets.symmetric(
                            horizontal: isExpanded ? 14 : 0,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? Colors.white : Colors.transparent,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: selected
                                ? [
                                    BoxShadow(
                                      color:
                                          Colors.black.withValues(alpha: 0.16),
                                      blurRadius: 10,
                                      spreadRadius: 1,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: isExpanded
                              ? Row(
                                  children: [
                                    iconWidget,
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: selected
                                              ? solidThemeColor
                                              : railFg,
                                          height: 1.3,
                                          shadows: selected
                                              ? null
                                              : const [
                                                  Shadow(
                                                    offset: Offset(0, 1),
                                                    blurRadius: 2,
                                                    color: Color(0x33000000),
                                                  ),
                                                ],
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Center(child: iconWidget),
                        );

                        final interactive = Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              switch (item.action) {
                                case _RailAction.search:
                                  showSearch(
                                    context: context,
                                    delegate: ChatSearchDelegate(lang: lang),
                                  );
                                case _RailAction.createGroup:
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const CreateGroupScreen(),
                                    ),
                                  );
                                case _RailAction.navigate:
                                  onDestinationSelected(item.index);
                              }
                            },
                            borderRadius: BorderRadius.circular(24),
                            hoverColor: Colors.white.withValues(alpha: 0.14),
                            child: itemBody,
                          ),
                        );

                        return isExpanded
                            ? interactive
                            : Tooltip(
                                message: item.label,
                                child: interactive,
                              );
                      }).toList(),
                    ),
                  ),
                ),
                if (auth.currentUser?.username != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Tooltip(
                      message: auth.currentUser?.username ?? '',
                      child: InkWell(
                        onTap: () => onDestinationSelected(2),
                        borderRadius: BorderRadius.circular(20),
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: railFg.withValues(alpha: 0.20),
                          child: Text(
                            (auth.currentUser?.username.isNotEmpty == true)
                                ? auth.currentUser!.username[0].toUpperCase()
                                : '?',
                            style: TextStyle(
                              color: railFg,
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
    ),
    );
  }
}

enum _RailAction { navigate, search, createGroup }

class _RailItem {
  final int index;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badgeCount;
  final _RailAction action;

  const _RailItem({
    required this.index,
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badgeCount = 0,
    this.action = _RailAction.navigate,
  });
}
