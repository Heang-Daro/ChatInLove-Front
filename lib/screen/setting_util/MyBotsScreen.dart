import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../model/Response/BotResponse.dart';
import '../../provider/AuthProvider.dart';
import '../../provider/ConversationProvider.dart';
import '../../service/BotService.dart';
import '../../util/BotBadge.dart';
import '../ConversationPage.dart';
import 'BotFormScreen.dart';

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
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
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
        title: Text('${bot.name} Ready!'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Bot Token:', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SelectableText(
              bot.botToken ?? 'Token hidden',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          if (bot.botToken != null && bot.botToken!.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: bot.botToken!));
                _toast('Bot token copied');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy Token'),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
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
        title: const Text('Regenerate Bot Token?'),
        content: Text(
          'The old token for @${bot.username} will stop working immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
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
        title: const Text('Delete Bot?'),
        content: Text('Delete @${bot.username} permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Bots'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadBots,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Colors.pinkAccent,
        foregroundColor: Colors.white,
        onPressed: _showCreateBotDialog,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Bot'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _loadBots,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _bots.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.smart_toy_outlined,
                            size: 56,
                            color: Colors.pinkAccent,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No bots yet',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Create a bot to automate replies or webhooks.',
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.pinkAccent,
                            ),
                            onPressed: _showCreateBotDialog,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Create Bot'),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                      itemCount: _bots.length,
                      itemBuilder: (ctx, i) {
                        final bot = _bots[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const CircleAvatar(
                                      backgroundColor: Colors.pinkAccent,
                                      child: Icon(
                                        Icons.smart_toy_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  bot.name,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                              ),
                                              const BotBadge(),
                                            ],
                                          ),
                                          Text(
                                            '@${bot.username}',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      onSelected: (val) {
                                        if (val == 'edit') {
                                          _showEditBotDialog(bot);
                                        } else if (val == 'regen') {
                                          _confirmRegenerateToken(bot);
                                        } else if (val == 'delete') {
                                          _confirmDeleteBot(bot);
                                        }
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Edit Settings'),
                                        ),
                                        PopupMenuItem(
                                          value: 'regen',
                                          child: Text('Regenerate Token'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text(
                                            'Delete Bot',
                                            style: TextStyle(
                                              color: Colors.redAccent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (bot.description != null &&
                                    bot.description!.trim().isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(bot.description!.trim()),
                                ],
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.pinkAccent,
                                      ),
                                      onPressed: () => _startChatWithBot(bot),
                                      icon: const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Start Chat'),
                                    ),
                                    if (bot.botToken != null &&
                                        bot.botToken!.isNotEmpty)
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          Clipboard.setData(
                                            ClipboardData(text: bot.botToken!),
                                          );
                                          _toast('Bot token copied');
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Copy Token'),
                                      ),
                                    OutlinedButton.icon(
                                      onPressed: () => _showEditBotDialog(bot),
                                      icon: const Icon(
                                        Icons.settings_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Settings'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
