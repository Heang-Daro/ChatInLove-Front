import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';

/// Floating Glassmorphic Bottom Navigation Bar matching modern iOS/Figma pill style.
/// Selected tab expands into a pill container showing [Icon + Label], while unselected tabs show [Icon].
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
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color navBgColor = activeBottomBarColor.withValues(
      alpha: isDark ? 0.32 : 0.88,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                blurRadius: 20,
                spreadRadius: 1,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(36),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: navBgColor,
                  borderRadius: BorderRadius.circular(36),
                  border: Border.all(
                    color: Colors.white
                        .withValues(alpha: isDark ? 0.22 : 0.45),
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
                              ? activeIconColor
                              : (isDark ? Colors.white70 : colors.onSurfaceVariant);

                          if (count == 0) {
                            return Icon(iconData, color: iconColor, size: 22);
                          }
                          return Badge(
                            label: Text('$count'),
                            backgroundColor: activeIconColor,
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
                              ? activeIconColor
                              : (isDark ? Colors.white70 : colors.onSurfaceVariant);

                          if (count == 0) {
                            return Icon(iconData, color: iconColor, size: 22);
                          }
                          return Badge(
                            label: Text('$count'),
                            backgroundColor: activeIconColor,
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
                            ? activeIconColor
                            : (isDark ? Colors.white70 : colors.onSurfaceVariant),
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
                            ? activeIconColor
                            : (isDark ? Colors.white70 : colors.onSurfaceVariant),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color pillColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.92);

    return GestureDetector(
      onTap: () => onDestinationSelected(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        padding: isSelected
            ? const EdgeInsets.symmetric(horizontal: 18, vertical: 10)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? pillColor : Colors.transparent,
          borderRadius: BorderRadius.circular(26),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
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
                  color: activeIconColor,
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
