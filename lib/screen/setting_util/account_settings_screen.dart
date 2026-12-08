import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/screen/SharedProfileScreen.dart';
import 'package:love_in_chat/service/ProfileShareService.dart';
import '../../util/ShareProfileBottomSheet.dart';
import 'AccountSwitcherScreen.dart';

class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final colors = Theme.of(context).colorScheme;
    final displayName = user?.username.trim().isNotEmpty == true
        ? user!.username
        : 'In Love user';
    final displayEmail = user?.email.trim().isNotEmpty == true
        ? user!.email
        : 'Email not available';
    final avatarUrl = user?.profileImageUrl?.trim().isNotEmpty == true
        ? resolveFileUrl(user!.profileImageUrl!)
        : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Account',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Share Profile',
            onPressed: user == null
                ? null
                : () => showShareProfileBottomSheet(context),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.pinkAccent.shade100,
                  Colors.pinkAccent.shade400,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.pinkAccent.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.white,
                  backgroundImage:
                      avatarUrl != null ? NetworkImage(avatarUrl) : null,
                  child: avatarUrl == null
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : 'U',
                          style: const TextStyle(
                            color: Colors.pinkAccent,
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  displayName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  displayEmail,
                  style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: user == null
                          ? null
                          : () => showShareProfileBottomSheet(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.pinkAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 19),
                      label: const Text(
                        'Share Profile',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Text(
            'Sharing & Visibility',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 1,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.share_rounded,
                    color: Colors.pinkAccent,
                  ),
                  title: const Text('Share Profile'),
                  subtitle: const Text(
                    'Send in ChatInLove or copy an external link',
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 15),
                  onTap: user == null
                      ? null
                      : () => showShareProfileBottomSheet(context),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(
                    Icons.visibility_outlined,
                    color: Colors.pinkAccent,
                  ),
                  title: const Text('Preview Public Card'),
                  subtitle: const Text('See what your shared link displays'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 15),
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
          ),
          const SizedBox(height: 20),
          Text(
            'Account Details',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 1,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.alternate_email_rounded,
                    color: Colors.pinkAccent,
                  ),
                  title: const Text('Username'),
                  subtitle: Text('@$displayName'),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(
                    Icons.email_outlined,
                    color: Colors.pinkAccent,
                  ),
                  title: const Text('Email address'),
                  subtitle: Text(displayEmail),
                ),
                const Divider(height: 1, indent: 56),
                const ListTile(
                  leading: Icon(
                    Icons.verified_user_outlined,
                    color: Colors.pinkAccent,
                  ),
                  title: Text('Account security'),
                  subtitle: Text(
                    'Your private info is never included in shared profile links.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.pinkAccent,
              side: const BorderSide(color: Colors.pinkAccent),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AccountSwitcherScreen()),
            ),
            icon: const Icon(Icons.switch_account_outlined),
            label: const Text('Switch / add account'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _confirmLogout(context, auth),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, AuthProvider auth) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You can sign back in to access your account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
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
