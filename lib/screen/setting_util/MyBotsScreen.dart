import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../model/Response/BotResponse.dart';
import '../../provider/AuthProvider.dart';
import '../../provider/ConversationProvider.dart';
import '../../service/BotService.dart';
import '../../theme/app_colors.dart';
import '../../util/BotBadge.dart';
import '../ConversationPage.dart';
import 'BotDeveloperHelperSheet.dart';
import 'BotFormScreen.dart';

/// Refactored Material 3 My Bots Management Screen.
/// Preserves all BotService REST API calls, token actions, and direct chat navigation.
class MyBotsScreen extends StatefulWidget {
  const MyBotsScreen({super.key});

  @override
  State<MyBotsScreen> createState() => _MyBotsScreenState();
}

class _MyBotsScreenState extends State<MyBotsScreen> {
  List<BotResponse> _bots = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBots();
  }

  Future<void> _loadBots() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = context.read<AuthProvider>();
      final list = await BotService.fetchMyBots(auth);
      if (!mounted) return;
      setState(() {
        _bots = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w500)),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _startChatWithBot(BotResponse bot) async {
    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    final convo = await convos.createPrivateConversation(auth, bot.botUserId);
    if (!mounted) return;
    if (convo == null) {
      _toast('Could not open chat with @${bot.username}');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConversationPage(
          conversationId: convo.id,
          chatName: bot.name.isNotEmpty ? bot.name : bot.username,
          avatar: Icons.smart_toy_rounded,
          isGroup: false,
        ),
      ),
    );
  }

  Future<void> _showCreateBotDialog() async {
    final created = await Navigator.of(context).push<BotResponse>(
      MaterialPageRoute(builder: (_) => const BotFormScreen()),
    );
    if (created != null && mounted) {
      setState(() => _bots.insert(0, created));
      _showTokenCreatedDialog(created);
    }
  }

  void _showTokenCreatedDialog(BotResponse bot) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('${bot.name} Ready!', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Bot Token:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.3)),
              ),
              child: SelectableText(
                bot.botToken ?? 'Token hidden',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              ),
            ),
          ],
        ),
        actions: [
          if (bot.botToken != null && bot.botToken!.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: bot.botToken!));
                _toast('Bot token copied to clipboard');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy Token'),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _startChatWithBot(bot);
            },
            icon: const Icon(Icons.chat_rounded, size: 18),
            label: const Text('Start Chat'),
          ),
        ],
      ),
    );
  }

  Future<void> _showEditBotDialog(BotResponse bot) async {
    final updated = await Navigator.of(context).push<BotResponse>(
      MaterialPageRoute(builder: (_) => BotFormScreen(existingBot: bot)),
    );
    if (updated != null && mounted) {
      setState(() {
        final idx = _bots.indexWhere((b) => b.id == updated.id);
        if (idx >= 0) _bots[idx] = updated;
      });
      _toast('Bot settings updated');
    }
  }

  Future<void> _confirmRegenerateToken(BotResponse bot) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Regenerate Bot Token?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('The old token for @${bot.username} will stop working immediately.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final auth = context.read<AuthProvider>();
      final updated = await BotService.regenerateToken(auth, bot.id);
      if (!mounted) return;
      setState(() {
        final idx = _bots.indexWhere((b) => b.id == updated.id);
        if (idx >= 0) _bots[idx] = updated;
      });
      _showTokenCreatedDialog(updated);
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _confirmDeleteBot(BotResponse bot) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Bot?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Delete @${bot.username} permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final auth = context.read<AuthProvider>();
      await BotService.deleteBot(auth, bot.id);
      if (!mounted) return;
      setState(() => _bots.removeWhere((b) => b.id == bot.id));
      _toast('Bot deleted');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'My Bots',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadBots,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 3,
        onPressed: _showCreateBotDialog,
        icon: const Icon(Icons.smart_toy_outlined),
        label: const Text('New Bot', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _loadBots,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : _bots.isEmpty
                  ? _EmptyBotsView(onCreate: _showCreateBotDialog)
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                      itemCount: _bots.length,
                      itemBuilder: (ctx, i) {
                        final bot = _bots[i];
                        return _BotCard(
                          bot: bot,
                          onOpenChat: () => _startChatWithBot(bot),
                          onCopyToken: () {
                            if (bot.botToken != null && bot.botToken!.isNotEmpty) {
                              Clipboard.setData(ClipboardData(text: bot.botToken!));
                              _toast('Bot token copied');
                            } else {
                              _showTokenCreatedDialog(bot);
                            }
                          },
                          onConfigure: () => _showEditBotDialog(bot),
                          onDevGuide: () => showBotDeveloperHelperSheet(context, bot),
                          onRegenerateToken: () => _confirmRegenerateToken(bot),
                          onDelete: () => _confirmDeleteBot(bot),
                        );
                      },
                    ),
    );
  }
}

// ── Bot Card Component ──────────────────────────────────────────────────────
class _BotCard extends StatelessWidget {
  final BotResponse bot;
  final VoidCallback onOpenChat;
  final VoidCallback onCopyToken;
  final VoidCallback onConfigure;
  final VoidCallback onDevGuide;
  final VoidCallback onRegenerateToken;
  final VoidCallback onDelete;

  const _BotCard({
    required this.bot,
    required this.onOpenChat,
    required this.onCopyToken,
    required this.onConfigure,
    required this.onDevGuide,
    required this.onRegenerateToken,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isActive = bot.isActive;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Avatar, Name, Status Pill & Menu
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: const BoxDecoration(
                    gradient: AppColors.brandGradient,
                    shape: BoxShape.circle,
                  ),
                  child: const CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.white,
                    child: Icon(
                      Icons.smart_toy_rounded,
                      color: AppColors.primary,
                      size: 26,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              bot.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const BotBadge(),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '@${bot.username}',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 13,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Status Pill
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.green.withValues(alpha: 0.12)
                                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              isActive ? 'Active' : 'Paused',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isActive ? Colors.green : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (val) {
                    if (val == 'dev') {
                      onDevGuide();
                    } else if (val == 'edit') {
                      onConfigure();
                    } else if (val == 'regen') {
                      onRegenerateToken();
                    } else if (val == 'delete') {
                      onDelete();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'dev', child: Text('Dev Guide & AI Kit')),
                    const PopupMenuItem(value: 'edit', child: Text('Edit Settings')),
                    const PopupMenuItem(value: 'regen', child: Text('Regenerate Token')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete Bot', style: TextStyle(color: colorScheme.error)),
                    ),
                  ],
                ),
              ],
            ),

            if (bot.description != null && bot.description!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                bot.description!.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: colorScheme.onSurface,
                ),
              ),
            ],

            const SizedBox(height: 12),
            Divider(height: 1, color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
            const SizedBox(height: 12),

            // Quick Action Buttons
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onOpenChat,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                  label: const Text('Open'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onDevGuide,
                  icon: const Icon(Icons.terminal_rounded, size: 16),
                  label: const Text('Dev Guide'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onCopyToken,
                  icon: const Icon(Icons.key_rounded, size: 16),
                  label: const Text('Token'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: onConfigure,
                  icon: const Icon(Icons.settings_outlined, size: 16),
                  label: const Text('Configure'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Empty Bots View Onboarding Component ─────────────────────────────────────
class _EmptyBotsView extends StatelessWidget {
  final VoidCallback onCreate;

  const _EmptyBotsView({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                size: 56,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'No bots yet',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a custom bot to automate responses, handle commands, and connect webhooks.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: onCreate,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create First Bot', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}
