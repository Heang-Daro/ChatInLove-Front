import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../model/Response/BotResponse.dart';
import '../../provider/AuthProvider.dart';
import '../../provider/ConversationProvider.dart';
import '../../service/BotService.dart';
import '../../util/BotBadge.dart';
import '../ConversationPage.dart';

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
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    bool saving = false;
    String? err;

    final created = await showDialog<BotResponse>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Create New Bot'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bot Name',
                      hintText: 'Love Helper',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: usernameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      hintText: 'love_helper_bot',
                      helperText: '5-50 chars, lowercase a-z, 0-9, _, ends with _bot',
                    ),
                    validator: (v) {
                      final u = v?.trim().toLowerCase() ?? '';
                      if (!RegExp(r'^[a-z0-9_]{5,50}$').hasMatch(u) ||
                          !u.endsWith('_bot')) {
                        return 'Must be 5-50 chars (a-z, 0-9, _) ending in _bot';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                      hintText: 'Helps plan dates',
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      err!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
              onPressed: saving
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setDlg(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        final auth = context.read<AuthProvider>();
                        final bot = await BotService.createBot(
                          auth,
                          name: nameCtrl.text,
                          username: usernameCtrl.text,
                          description: descCtrl.text,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, bot);
                      } catch (e) {
                        setDlg(() {
                          saving = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Create'),
            ),
          ],
        ),
      ),
    );

    Future<void>.delayed(const Duration(milliseconds: 500), () {
      nameCtrl.dispose();
      usernameCtrl.dispose();
      descCtrl.dispose();
    });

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
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: bot.name);
    final descCtrl = TextEditingController(text: bot.description ?? '');
    final webhookCtrl = TextEditingController(text: bot.webhookUrl ?? '');
    final secretCtrl = TextEditingController();
    final cmdCtrl = TextEditingController(
      text: bot.commands.isNotEmpty ? bot.commands.first.command : '/start',
    );
    final cmdDescCtrl = TextEditingController(
      text: bot.commands.isNotEmpty
          ? bot.commands.first.description
          : 'Start bot',
    );
    final triggerCtrl = TextEditingController(
      text: bot.autoReplyRules.isNotEmpty
          ? bot.autoReplyRules.first.trigger
          : '/start',
    );
    final replyCtrl = TextEditingController(
      text: bot.autoReplyRules.isNotEmpty
          ? bot.autoReplyRules.first.response
          : 'Welcome to ${bot.name}!',
    );
    bool isActive = bot.isActive;
    bool saving = false;
    String? err;

    final updated = await showDialog<BotResponse>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Settings • @${bot.username}'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bot Active'),
                    value: isActive,
                    onChanged: (v) => setDlg(() => isActive = v),
                  ),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Bot Name'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: descCtrl,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: webhookCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Webhook URL (https:// or empty)',
                      hintText: 'https://your-server.com/webhook',
                    ),
                    validator: (v) {
                      final val = v?.trim() ?? '';
                      if (val.isNotEmpty && !val.startsWith('https://')) {
                        return 'Webhook URL must start with https://';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: secretCtrl,
                    decoration: InputDecoration(
                      labelText: bot.hasWebhookSecret
                          ? 'New Webhook Secret (leave blank to keep)'
                          : 'Webhook Secret (optional)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Default Command & Auto-Reply',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: cmdCtrl,
                    decoration: const InputDecoration(labelText: 'Command'),
                  ),
                  TextFormField(
                    controller: cmdDescCtrl,
                    decoration: const InputDecoration(labelText: 'Command Description'),
                  ),
                  TextFormField(
                    controller: triggerCtrl,
                    decoration: const InputDecoration(labelText: 'Auto-Reply Trigger'),
                  ),
                  TextFormField(
                    controller: replyCtrl,
                    decoration: const InputDecoration(labelText: 'Auto-Reply Response'),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
              onPressed: saving
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setDlg(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        final auth = context.read<AuthProvider>();
                        final commands = cmdCtrl.text.trim().isNotEmpty
                            ? [
                                BotCommandItem(
                                  command: cmdCtrl.text.trim(),
                                  description: cmdDescCtrl.text.trim(),
                                ),
                              ]
                            : <BotCommandItem>[];
                        final rules = triggerCtrl.text.trim().isNotEmpty &&
                                replyCtrl.text.trim().isNotEmpty
                            ? [
                                BotAutoReplyRule(
                                  trigger: triggerCtrl.text.trim(),
                                  response: replyCtrl.text.trim(),
                                ),
                              ]
                            : <BotAutoReplyRule>[];
                        final saved = await BotService.updateBotSettings(
                          auth,
                          bot.id,
                          name: nameCtrl.text,
                          description: descCtrl.text,
                          webhookUrl: webhookCtrl.text,
                          webhookSecret: secretCtrl.text,
                          commands: commands,
                          autoReplyRules: rules,
                          isActive: isActive,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, saved);
                      } catch (e) {
                        setDlg(() {
                          saving = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );

    Future<void>.delayed(const Duration(milliseconds: 500), () {
      nameCtrl.dispose();
      descCtrl.dispose();
      webhookCtrl.dispose();
      secretCtrl.dispose();
      cmdCtrl.dispose();
      cmdDescCtrl.dispose();
      triggerCtrl.dispose();
      replyCtrl.dispose();
    });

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
