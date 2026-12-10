import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/widget/focusable_slide_nav_bar.dart';

/// Floating Capsule Navigation Bar powered by [FocusableSlideNavBar].
/// Supports real-time fractional [pageOffset] lockstep sync, horizontal drag scrubbing,
/// tap switching, and D-Pad / Keyboard focus.
class GlassmorphicBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final double? pageOffset;
  final ValueChanged<int> onDestinationSelected;
  final void Function(double fraction, double viewportWidth)? onScrubFraction;
  final Color activeBottomBarColor;
  final Color activeIconColor;

  const GlassmorphicBottomNavBar({
    super.key,
    required this.selectedIndex,
    this.pageOffset,
    required this.onDestinationSelected,
    this.onScrubFraction,
    required this.activeBottomBarColor,
    required this.activeIconColor,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();

    return Consumer2<ConversationProvider, AuthProvider>(
      builder: (context, convo, auth, _) {
        final unreadChats = convo.unreadConversationCount(auth.currentUserId);
        final unreadRequests = convo.incomingRequests.length;

        final items = [
          NavItemData(
            label: lang.tr('nav_chats'),
            icon: Icons.wechat_outlined,
            activeIcon: Icons.wechat,
            badge: unreadChats > 0 ? Text('$unreadChats') : null,
          ),
          NavItemData(
            label: lang.tr('nav_requests'),
            icon: Icons.message_outlined,
            activeIcon: Icons.message,
            badge: unreadRequests > 0 ? Text('$unreadRequests') : null,
          ),
          NavItemData(
            label: lang.tr('nav_profile'),
            icon: Icons.person_outline,
            activeIcon: Icons.person,
          ),
          NavItemData(
            label: lang.tr('nav_settings'),
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings,
          ),
        ];

        return FocusableSlideNavBar(
          currentIndex: selectedIndex,
          pageOffset: pageOffset,
          items: items,
          onChanged: onDestinationSelected,
          onScrubFraction: onScrubFraction,
          activeBottomBarColor: activeBottomBarColor,
          activeIconColor: activeIconColor,
        );
      },
    );
  }
}
