import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/screen/LoginScreen.dart';
import 'package:love_in_chat/service/AccountManager.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/SaveAccountPromptHelper.dart';

/// Opens the Material 3 Switch Account Modal Bottom Sheet.
Future<void> showSwitchAccountSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _SwitchAccountSheet(),
  );
}

/// Backward-compatible alias for [showSwitchAccountSheet].
Future<void> showAccountSwitcherSheet(BuildContext context) =>
    showSwitchAccountSheet(context);

/// Full-screen account manager for managing and removing saved accounts.
class AccountSwitcherScreen extends StatefulWidget {
  const AccountSwitcherScreen({super.key});

  @override
  State<AccountSwitcherScreen> createState() => _AccountSwitcherScreenState();
}

class _AccountSwitcherScreenState extends State<AccountSwitcherScreen> {
  String? _switchingId;

  Future<void> _switch(SavedAccount account, String? activeId) async {
    if (account.userId == activeId) return;

    final auth = context.read<AuthProvider>();
    await promptSaveAccountIfNeeded(context, auth: auth);

    if (!mounted) return;
    setState(() => _switchingId = account.userId);

    final chatRepo = context.read<ChatRepository>();
    final ok = await auth.switchAccount(account.userId, null);

    if (!mounted) return;
    setState(() => _switchingId = null);

    if (ok) {
      await chatRepo.syncUserScope(auth.currentUserId);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not switch to ${account.displayName}. Sign in again.'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _addAccount() {
    final auth = context.read<AuthProvider>();
    auth.softLogout();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          onThemeChanged: (_) {},
          currentThemeMode: ThemeMode.system,
          isAddingAccount: true,
        ),
      ),
    );
  }

  Future<void> _remove(SavedAccount account, String? activeId) async {
    final lang = context.read<LanguageProvider>();
    final removeBody = lang
        .tr('remove_account_body')
        .replaceAll('{name}', account.displayName);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          lang.tr('remove_account_title'),
          style: const TextStyle(fontWeight: FontWeight.bold, height: 1.35),
        ),
        content: Text(
          removeBody,
          style: const TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(lang.tr('cancel'), style: const TextStyle(height: 1.35)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lang.tr('remove'), style: const TextStyle(height: 1.35)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final auth = context.read<AuthProvider>();
    if (account.userId == activeId) {
      final convos = context.read<ConversationProvider>();
      final chatRepo = context.read<ChatRepository>();
      convos.resetForAccountSwitch();
      await chatRepo.clearLocalData();
      await auth.logout(removeSaved: true);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      await auth.removeSavedAccount(account.userId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthProvider>();
    final lang = context.watch<LanguageProvider>();
    final activeId = auth.currentUserId;
    final accounts = auth.savedAccounts;
    final activeAccounts = accounts.where((a) => a.userId == activeId).toList();
    final otherAccounts = accounts.where((a) => a.userId != activeId).toList();

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          lang.tr('switch_account'),
          style: const TextStyle(fontWeight: FontWeight.w700, height: 1.35),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: accounts.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.manage_accounts_outlined,
                          size: 56,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          lang.tr('no_saved_accounts'),
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (activeAccounts.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            lang.tr('current_account'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        ...activeAccounts.map(
                          (a) => _AccountOptionTile(
                            account: a,
                            isActive: true,
                            isSwitching: false,
                            onTap: () {},
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (otherAccounts.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            lang.tr('switch_to_another_account'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            children: [
                              for (int i = 0; i < otherAccounts.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    indent: 58,
                                    endIndent: 16,
                                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                                  ),
                                _buildOtherManagementTile(
                                  otherAccounts[i],
                                  activeId,
                                  lang,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _addAccount,
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 19),
                  label: Text(
                    lang.tr('add_another_account'),
                    style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtherManagementTile(
    SavedAccount a,
    String? activeId,
    LanguageProvider lang,
  ) {
    final isSwitching = _switchingId == a.userId;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: _AccountAvatar(name: a.displayName, url: a.profileImageUrl),
      title: Text(
        a.displayName,
        style: const TextStyle(fontWeight: FontWeight.w600, height: 1.3),
      ),
      subtitle: Text(
        '@${a.username.isNotEmpty ? a.username : a.email}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(height: 1.35),
      ),
      trailing: isSwitching
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => _switch(a, activeId),
                  child: Text(
                    lang.tr('switch'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: lang.tr('remove'),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: Theme.of(context).colorScheme.error,
                  onPressed: () => _remove(a, activeId),
                ),
              ],
            ),
      onTap: isSwitching ? null : () => _switch(a, activeId),
    );
  }
}

// ── Material 3 Modal Bottom Sheet Implementation ────────────────────────────
class _SwitchAccountSheet extends StatefulWidget {
  const _SwitchAccountSheet();

  @override
  State<_SwitchAccountSheet> createState() => _SwitchAccountSheetState();
}

class _SwitchAccountSheetState extends State<_SwitchAccountSheet> {
  String? _switchingId;

  Future<void> _switch(SavedAccount account, String? activeId) async {
    if (account.userId == activeId) {
      Navigator.pop(context);
      return;
    }
    if (_switchingId != null) return;

    final auth = context.read<AuthProvider>();
    await promptSaveAccountIfNeeded(context, auth: auth);

    if (!mounted) return;
    setState(() => _switchingId = account.userId);

    final chatRepo = context.read<ChatRepository>();
    final ok = await auth.switchAccount(account.userId, null);

    if (!mounted) return;
    setState(() => _switchingId = null);

    if (ok) {
      await chatRepo.syncUserScope(auth.currentUserId);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not switch to ${account.displayName}. Sign in again.'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _addAccount() {
    Navigator.pop(context);
    final auth = context.read<AuthProvider>();
    auth.softLogout();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          onThemeChanged: (_) {},
          currentThemeMode: ThemeMode.system,
          isAddingAccount: true,
        ),
      ),
    );
  }

  void _manageAccounts() {
    Navigator.pop(context);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AccountSwitcherScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthProvider>();
    final lang = context.watch<LanguageProvider>();
    final activeId = auth.currentUserId;
    final accounts = auth.savedAccounts;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  lang.tr('switch_account'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
              TextButton(
                onPressed: _manageAccounts,
                child: Text(
                  lang.tr('manage'),
                  style: const TextStyle(fontWeight: FontWeight.w600, height: 1.35),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              physics: const BouncingScrollPhysics(),
              itemCount: accounts.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final a = accounts[index];
                final isActive = a.userId == activeId;
                final isSwitching = _switchingId == a.userId;

                return _AccountOptionTile(
                  account: a,
                  isActive: isActive,
                  isSwitching: isSwitching,
                  onTap: () => _switch(a, activeId),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Divider(
            height: 1,
            indent: 4,
            endIndent: 4,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 12),

          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _addAccount,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        color: colorScheme.onSecondaryContainer,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Text(
                      lang.tr('add_another_account'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Account Option Tile Widget ───────────────────────────────────────────────
class _AccountOptionTile extends StatelessWidget {
  final SavedAccount account;
  final bool isActive;
  final bool isSwitching;
  final VoidCallback onTap;

  const _AccountOptionTile({
    required this.account,
    required this.isActive,
    required this.isSwitching,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: isActive
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: isActive
            ? Border.all(color: colorScheme.primary, width: 1.2)
            : Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.2)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                _AccountAvatar(
                  name: account.displayName,
                  url: account.profileImageUrl,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                          color: isActive ? colorScheme.primary : colorScheme.onSurface,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${account.username.isNotEmpty ? account.username : account.email}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorScheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isSwitching)
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colorScheme.primary,
                    ),
                  )
                else if (isActive)
                  Icon(
                    Icons.check_circle_rounded,
                    color: colorScheme.primary,
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Small Avatar Component ──────────────────────────────────────────────────
class _AccountAvatar extends StatelessWidget {
  final String name;
  final String? url;

  const _AccountAvatar({required this.name, this.url});

  @override
  Widget build(BuildContext context) {
    final hasUrl = url != null && url!.trim().isNotEmpty;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    final fallback = Text(
      initial,
      style: const TextStyle(
        color: AppColors.primary,
        fontWeight: FontWeight.bold,
        fontSize: 18,
      ),
    );

    return CircleAvatar(
      radius: 22,
      backgroundColor: AppColors.primary.withValues(alpha: 0.15),
      child: hasUrl
          ? ClipOval(
              child: Image.network(
                resolveFileUrl(url!.trim()),
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
            )
          : fallback,
    );
  }
}
