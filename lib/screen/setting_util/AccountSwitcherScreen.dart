import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/AccountManager.dart';
import 'add_account_screen.dart';

const Color _brand = Colors.pinkAccent;

/// Opens a quick Instagram/Telegram-style bottom sheet so the user can switch
/// back and forth between saved accounts in a single tap.
Future<void> showAccountSwitcherSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _AccountSwitcherSheet(),
  );
}

/// Full-screen account manager: shows saved accounts, lets the user switch,
/// add a new account, or remove one.
class AccountSwitcherScreen extends StatefulWidget {
  const AccountSwitcherScreen({super.key});

  @override
  State<AccountSwitcherScreen> createState() => _AccountSwitcherScreenState();
}

class _AccountSwitcherScreenState extends State<AccountSwitcherScreen> {
  List<SavedAccount> _accounts = [];
  String? _activeId;
  bool _loading = true;
  String? _switchingId; // which account is currently being switched to

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await AccountManager.getAll();
    final activeId = context.read<AuthProvider>().currentUserId;
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _activeId = activeId;
      _loading = false;
    });
  }

  // ── Switch to a different saved account ───────────────────────────────────
  Future<void> _switch(SavedAccount account) async {
    if (account.userId == _activeId) return;
    setState(() => _switchingId = account.userId);

    final auth = context.read<AuthProvider>();
    final chatRepo = context.read<ChatRepository>();

    final ok = await auth.switchAccount(account.userId, null);

    if (!mounted) return;
    setState(() => _switchingId = null);

    if (ok) {
      await chatRepo.syncUserScope(auth.currentUserId);
      if (!mounted) return;
      // Pop all the way back to the root (HomeScreen rebuilds via Consumer).
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Could not switch to ${account.username}. '
              'Please sign in again.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      // The session expired — reload the list (account was removed).
      await _load();
    }
  }

  // ── Add another account (opens separate AddAccountScreen) ─────────────────
  void _addAccount() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AddAccountScreen()),
    );
  }

  // ── Remove a saved account ────────────────────────────────────────────────
  Future<void> _remove(SavedAccount account) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove account?'),
        content: Text(
            'Remove ${account.username} from this device? '
            'You can sign in again to add it back.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    if (account.userId == _activeId) {
      // Logging out of the active account.
      final auth = context.read<AuthProvider>();
      final convos = context.read<ConversationProvider>();
      final chatRepo = context.read<ChatRepository>();
      convos.resetForAccountSwitch();
      await chatRepo.clearLocalData();
      await auth.logout();
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else {
      await AccountManager.removeAccount(account.userId);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeAccounts =
        _accounts.where((a) => a.userId == _activeId).toList();
    final otherAccounts =
        _accounts.where((a) => a.userId != _activeId).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _brand,
        foregroundColor: Colors.white,
        title: const Text('Switch account'),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _brand))
          : Column(
              children: [
                Expanded(
                  child: _accounts.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.manage_accounts_outlined,
                                  size: 56,
                                  color: scheme.onSurfaceVariant),
                              const SizedBox(height: 12),
                              Text('No saved accounts',
                                  style: TextStyle(
                                      color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                          children: [
                            if (activeAccounts.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(left: 4, bottom: 8),
                                child: Text(
                                  'Current account',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              ...activeAccounts.map((a) => Card(
                                    elevation: 0,
                                    color: _brand.withValues(alpha: 0.07),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(
                                        color: _brand.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: ListTile(
                                      contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 16, vertical: 8),
                                      leading: Stack(
                                        alignment: Alignment.bottomRight,
                                        children: [
                                          _Avatar(
                                              name: a.username,
                                              url: a.profileImageUrl),
                                          Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: Colors.green,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color: scheme.surface,
                                                  width: 2),
                                            ),
                                          ),
                                        ],
                                      ),
                                      title: Text(
                                        a.username,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      subtitle: Text(
                                        a.email,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: _brand.withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: const Text(
                                          'Active',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _brand,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )),
                              const SizedBox(height: 20),
                            ],
                            if (otherAccounts.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(left: 4, bottom: 8),
                                child: Text(
                                  'Switch to another account',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Card(
                                elevation: 0,
                                color: scheme.surfaceContainerLow,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    for (int i = 0;
                                        i < otherAccounts.length;
                                        i++) ...[
                                      if (i > 0)
                                        const Divider(height: 1, indent: 72),
                                      _buildOtherTile(otherAccounts[i]),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                ),

                // ── Add account button ───────────────────────────────────
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _brand,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _addAccount,
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 19),
                        label: const Text(
                          'Add another account',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildOtherTile(SavedAccount a) {
    final isSwitching = _switchingId == a.userId;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: _Avatar(name: a.username, url: a.profileImageUrl),
      title: Text(
        a.username,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        a.email,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: isSwitching
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2, color: _brand),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brand,
                    side: BorderSide(color: _brand.withValues(alpha: 0.5)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: () => _switch(a),
                  child: const Text(
                    'Switch',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: Colors.redAccent,
                  onPressed: () => _remove(a),
                ),
              ],
            ),
      onTap: isSwitching ? null : () => _switch(a),
    );
  }
}

class _AccountSwitcherSheet extends StatefulWidget {
  const _AccountSwitcherSheet();

  @override
  State<_AccountSwitcherSheet> createState() => _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends State<_AccountSwitcherSheet> {
  List<SavedAccount> _accounts = [];
  String? _activeId;
  bool _loading = true;
  String? _switchingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accounts = await AccountManager.getAll();
    final activeId = context.read<AuthProvider>().currentUserId;
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _activeId = activeId;
      _loading = false;
    });
  }

  Future<void> _switch(SavedAccount account) async {
    if (account.userId == _activeId || _switchingId != null) return;
    setState(() => _switchingId = account.userId);
    final auth = context.read<AuthProvider>();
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
          content: Text(
              'Could not switch to ${account.username}. Please sign in again.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  void _addAccount() {
    Navigator.pop(context);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AddAccountScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Switch account',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AccountSwitcherScreen(),
                      ),
                    );
                  },
                  child: const Text('Manage'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator(color: _brand)),
              )
            else ...[
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _accounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final a = _accounts[i];
                    final isActive = a.userId == _activeId;
                    final isSwitching = _switchingId == a.userId;
                    return Material(
                      color: isActive
                          ? _brand.withValues(alpha: 0.08)
                          : scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: _Avatar(
                            name: a.username, url: a.profileImageUrl),
                        title: Text(
                          a.username,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: isActive ? _brand : scheme.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          a.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: isSwitching
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: _brand),
                              )
                            : isActive
                                ? const Icon(Icons.check_circle_rounded,
                                    color: _brand)
                                : const Icon(Icons.swap_horiz_rounded),
                        onTap: isActive ? null : () => _switch(a),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _addAccount,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: const Text('Add another account'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Small avatar widget ───────────────────────────────────────────────────────
class _Avatar extends StatelessWidget {
  final String name;
  final String? url;

  const _Avatar({required this.name, this.url});

  @override
  Widget build(BuildContext context) {
    final hasUrl = url != null && url!.trim().isNotEmpty;
    final fallback = Text(
      name.isNotEmpty ? name[0].toUpperCase() : '?',
      style: const TextStyle(
        color: _brand,
        fontWeight: FontWeight.w700,
        fontSize: 18,
      ),
    );
    return CircleAvatar(
      radius: 24,
      backgroundColor: _brand.withValues(alpha: 0.15),
      child: hasUrl
          ? ClipOval(
              child: Image.network(
                url!.trim(),
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
              ),
            )
          : fallback,
    );
  }
}
