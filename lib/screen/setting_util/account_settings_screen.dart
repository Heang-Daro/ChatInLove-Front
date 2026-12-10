import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/screen/SharedProfileScreen.dart';
import 'package:love_in_chat/service/ProfileShareService.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import '../../util/ShareProfileBottomSheet.dart';
import '../../util/SaveAccountPromptHelper.dart';
import 'AccountSwitcherScreen.dart';

/// Refactored Material 3 Account Settings Screen.
/// Preserves all AuthProvider, ConversationProvider, and ChatRepository bindings.
class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final colorScheme = Theme.of(context).colorScheme;

    final displayName = user?.displayName ??
        (user?.username.trim().isNotEmpty == true
            ? user!.username
            : 'In Love user');
    final usernameHandle = user?.username ?? '';
    final displayEmail = user?.email.trim().isNotEmpty == true
        ? user!.email
        : 'Email not available';
    final avatarUrl = user?.profileImageUrl?.trim().isNotEmpty == true
        ? resolveFileUrl(user!.profileImageUrl!)
        : null;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Account',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
        ),
        actions: [
          IconButton(
            tooltip: 'Share Profile',
            onPressed: user == null
                ? null
                : () => showShareProfileBottomSheet(context),
            icon: const Icon(Icons.qr_code_2_rounded),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ── 1. Compact Account Header Card ────────────────────────────────
          _AccountHeaderCard(
            user: user,
            displayName: displayName,
            usernameHandle: usernameHandle,
            displayEmail: displayEmail,
            avatarUrl: avatarUrl,
            onShare: user == null
                ? null
                : () => showShareProfileBottomSheet(context),
          ),
          const SizedBox(height: 20),

          // ── 2. Sharing & Visibility ───────────────────────────────────────
          const _SectionHeader(title: 'SHARING & VISIBILITY'),
          const SizedBox(height: 8),
          _SettingsGroupCard(
            children: [
              _SettingsTile(
                icon: Icons.share_rounded,
                iconColor: AppColors.primary,
                title: 'Share Profile',
                subtitle: 'Send in ChatInLove or copy an external link',
                onTap: user == null
                    ? null
                    : () => showShareProfileBottomSheet(context),
              ),
              _SettingsTile(
                icon: Icons.visibility_outlined,
                iconColor: AppColors.primary,
                title: 'Preview Public Card',
                subtitle: 'See what your shared link displays',
                onTap: user == null
                    ? null
                    : () {
                        final preview = SharedProfileData.fromUser(user);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SharedProfileScreen(
                              shareToken: preview.shareToken,
                              initialData: preview,
                            ),
                          ),
                        );
                      },
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 3. Account Details & Security ─────────────────────────────────
          const _SectionHeader(title: 'ACCOUNT & SECURITY'),
          const SizedBox(height: 8),
          _SettingsGroupCard(
            children: [
              _SettingsTile(
                icon: Icons.alternate_email_rounded,
                iconColor: AppColors.primary,
                title: 'Username',
                subtitle: usernameHandle.isNotEmpty ? '@$usernameHandle' : 'Not set',
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              ),
              _SettingsTile(
                icon: Icons.email_outlined,
                iconColor: AppColors.primary,
                title: 'Email Address',
                subtitle: displayEmail,
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              ),
              const _SettingsTile(
                icon: Icons.verified_user_outlined,
                iconColor: AppColors.primary,
                title: 'Account Protection',
                subtitle: 'Private data is never included in shared profile links',
                showChevron: false,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 4. Account Management & Actions ───────────────────────────────
          const _SectionHeader(title: 'ACCOUNT MANAGEMENT'),
          const SizedBox(height: 8),
          _SettingsGroupCard(
            children: [
              _SettingsTile(
                icon: Icons.switch_account_outlined,
                iconColor: AppColors.primary,
                title: 'Switch or Add Account',
                subtitle: 'Manage multiple active accounts',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const AccountSwitcherScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 5. Destructive Action Card (Sign out) ─────────────────────────
          Container(
            decoration: BoxDecoration(
              color: colorScheme.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colorScheme.error.withValues(alpha: 0.3),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _confirmLogout(context, auth),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colorScheme.error.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.logout_rounded,
                          color: colorScheme.error,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sign out',
                              style: TextStyle(
                                color: colorScheme.error,
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Sign out of this device',
                              style: TextStyle(
                                color: colorScheme.error.withValues(alpha: 0.8),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colorScheme.error,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, AuthProvider auth) async {
    await promptSaveAccountIfNeeded(context, auth: auth);
    if (!context.mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Sign out?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text('You will need to sign in again to access your account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    final convos = context.read<ConversationProvider>();
    final chatRepo = context.read<ChatRepository>();
    convos.resetForAccountSwitch();
    await chatRepo.clearLocalData();
    await auth.logout();
    if (context.mounted) Navigator.pop(context);
  }
}

// ── 1. Compact Account Header Card ─────────────────────────────────────────
class _AccountHeaderCard extends StatelessWidget {
  final UserResponse? user;
  final String displayName;
  final String usernameHandle;
  final String displayEmail;
  final String? avatarUrl;
  final VoidCallback? onShare;

  const _AccountHeaderCard({
    required this.user,
    required this.displayName,
    required this.usernameHandle,
    required this.displayEmail,
    required this.avatarUrl,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final initial = displayName.trim().isNotEmpty
        ? displayName.trim()[0].toUpperCase()
        : 'U';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.primary.withValues(alpha: 0.15),
            backgroundImage:
                avatarUrl != null ? NetworkImage(avatarUrl!) : null,
            child: avatarUrl == null
                ? Text(
                    initial,
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  usernameHandle.isNotEmpty ? '@$usernameHandle' : displayEmail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: onShare,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Share',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Section Header Component ────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// ── 3. Grouped Settings Section Container ────────────────────────────────────
class _SettingsGroupCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsGroupCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dividerColor = colorScheme.outlineVariant.withValues(alpha: 0.3);

    final List<Widget> dividedChildren = [];
    for (int i = 0; i < children.length; i++) {
      dividedChildren.add(children[i]);
      if (i < children.length - 1) {
        dividedChildren.add(Divider(
          height: 1,
          indent: 58,
          endIndent: 16,
          color: dividerColor,
        ));
      }
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dividerColor),
      ),
      child: Column(children: dividedChildren),
    );
  }
}

// ── 4. Consistent Settings Tile Component ────────────────────────────────────
class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          height: 1.3,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
      trailing: trailing ??
          (showChevron && onTap != null
              ? const Icon(Icons.chevron_right_rounded, size: 20)
              : null),
      onTap: onTap,
    );
  }
}
