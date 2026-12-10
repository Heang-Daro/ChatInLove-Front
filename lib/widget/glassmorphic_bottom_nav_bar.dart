import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';

/// Floating Capsule Navigation Bar matching the exact design screenshot.
/// Outer floating bar is vibrant theme pink. Selected tab expands into a pure white
/// pill container showing [Pink Icon + Pink Label], while unselected tabs show [White Icon].
class GlassmorphicBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Color activeBottomBarColor;
  final Color activeIconColor;

  const GlassmorphicBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.activeBottomBarColor,
    required this.activeIconColor,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            boxShadow: [
              BoxShadow(
                color: activeBottomBarColor.withValues(
                  alpha: isDark ? 0.45 : 0.38,
                ),
                blurRadius: 18,
                spreadRadius: 1,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: activeBottomBarColor,
                  borderRadius: BorderRadius.circular(36),
                  border: Border.all(
                    color: Colors.white
                        .withValues(alpha: isDark ? 0.25 : 0.42),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Tab 0: Chats
                    _buildNavItem(
                      context: context,
                      index: 0,
                      label: lang.tr('nav_chats'),
                      icon: Consumer2<ConversationProvider, AuthProvider>(
                        builder: (_, convo, auth, child) {
                          final count = convo
                              .unreadConversationCount(auth.currentUserId);
                          final iconData = selectedIndex == 0
                              ? Icons.chat_bubble_rounded
                              : Icons.chat_bubble_outline_rounded;
                          final iconColor = selectedIndex == 0
                              ? activeBottomBarColor
                              : Colors.white;

                          if (count == 0) {
                            return Icon(iconData, color: iconColor, size: 22);
                          }
                          return Badge(
                            label: Text('$count'),
                            backgroundColor: selectedIndex == 0
                                ? activeBottomBarColor
                                : Colors.white,
                            textColor: selectedIndex == 0
                                ? Colors.white
                                : activeBottomBarColor,
                            child: Icon(iconData, color: iconColor, size: 22),
                          );
                        },
                      ),
                    ),

                    // Tab 1: Requests
                    _buildNavItem(
                      context: context,
                      index: 1,
                      label: lang.tr('nav_requests'),
                      icon: Consumer<ConversationProvider>(
                        builder: (_, convo, child) {
                          final count = convo.incomingRequests.length;
                          final iconData = selectedIndex == 1
                              ? Icons.mark_email_unread_rounded
                              : Icons.mark_email_unread_outlined;
                          final iconColor = selectedIndex == 1
                              ? activeBottomBarColor
                              : Colors.white;

                          if (count == 0) {
                            return Icon(iconData, color: iconColor, size: 22);
                          }
                          return Badge(
                            label: Text('$count'),
                            backgroundColor: selectedIndex == 1
                                ? activeBottomBarColor
                                : Colors.white,
                            textColor: selectedIndex == 1
                                ? Colors.white
                                : activeBottomBarColor,
                            child: Icon(iconData, color: iconColor, size: 22),
                          );
                        },
                      ),
                    ),

                    // Tab 2: Profile
                    _buildNavItem(
                      context: context,
                      index: 2,
                      label: lang.tr('nav_profile'),
                      icon: Icon(
                        selectedIndex == 2
                            ? Icons.person_rounded
                            : Icons.person_outline_rounded,
                        color: selectedIndex == 2
                            ? activeBottomBarColor
                            : Colors.white,
                        size: 22,
                      ),
                    ),

                    // Tab 3: Settings
                    _buildNavItem(
                      context: context,
                      index: 3,
                      label: lang.tr('nav_settings'),
                      icon: Icon(
                        selectedIndex == 3
                            ? Icons.tune_rounded
                            : Icons.tune_outlined,
                        color: selectedIndex == 3
                            ? activeBottomBarColor
                            : Colors.white,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required int index,
    required String label,
    required Widget icon,
  }) {
    final isSelected = selectedIndex == index;

    return GestureDetector(
      onTap: () => onDestinationSelected(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        padding: isSelected
            ? const EdgeInsets.symmetric(horizontal: 20, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            if (isSelected) ...[
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: activeBottomBarColor,
                  height: 1.35,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
