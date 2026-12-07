import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../model/Response/BotResponse.dart';
import '../../provider/AuthProvider.dart';
import '../../service/BotService.dart';

class _CommandPair {
  final TextEditingController command;
  final TextEditingController description;

  _CommandPair({String cmd = '', String desc = ''})
      : command = TextEditingController(text: cmd),
        description = TextEditingController(text: desc);

  void dispose() {
    command.dispose();
    description.dispose();
  }
}

class _RulePair {
  final TextEditingController trigger;
  final TextEditingController response;

  _RulePair({String trig = '', String resp = ''})
      : trigger = TextEditingController(text: trig),
        response = TextEditingController(text: resp);

  void dispose() {
    trigger.dispose();
    response.dispose();
  }
}

class BotFormScreen extends StatefulWidget {
  final BotResponse? existingBot;

  const BotFormScreen({super.key, this.existingBot});

  bool get isEditing => existingBot != null;

  @override
  State<BotFormScreen> createState() => _BotFormScreenState();
}

class _BotFormScreenState extends State<BotFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _webhookCtrl;
  final TextEditingController _secretCtrl = TextEditingController();

  final List<_CommandPair> _commands = [];
  final List<_RulePair> _rules = [];

  bool _isActive = true;
  bool _usernameManuallyEdited = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final bot = widget.existingBot;
    _nameCtrl = TextEditingController(text: bot?.name ?? '');
    _usernameCtrl = TextEditingController(text: bot?.username ?? '');
    _descCtrl = TextEditingController(text: bot?.description ?? '');
    _webhookCtrl = TextEditingController(text: bot?.webhookUrl ?? '');
    _isActive = bot?.isActive ?? true;

    if (bot != null) {
      for (final c in bot.commands) {
        _commands.add(_CommandPair(cmd: c.command, desc: c.description));
      }
      for (final r in bot.autoReplyRules) {
        _rules.add(_RulePair(trig: r.trigger, resp: r.response));
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _descCtrl.dispose();
    _webhookCtrl.dispose();
    _secretCtrl.dispose();
    for (final c in _commands) {
      c.dispose();
    }
    for (final r in _rules) {
      r.dispose();
    }
    super.dispose();
  }

  String _suggestBotUsername(String rawName) {
    final slug = rawName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (slug.isEmpty) return '';
    final base = slug.endsWith('_bot') ? slug : '${slug}_bot';
    return base.length > 50 ? '${base.substring(0, 46)}_bot' : base;
  }

  String _normalizeBotUsername(String rawUsername) {
    var u = rawUsername
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'^_+'), '');
    if (u.isNotEmpty && !u.endsWith('_bot')) {
      u = '${u}_bot';
    }
    return u;
  }

  InputDecoration _dec(String label, {String? hint, String? helper, String? prefix}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      errorMaxLines: 2,
      prefixText: prefix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!widget.isEditing) {
      final normalized = _normalizeBotUsername(_usernameCtrl.text);
      if (normalized.isNotEmpty && normalized != _usernameCtrl.text.trim()) {
        _usernameCtrl.text = normalized;
      }
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final auth = context.read<AuthProvider>();
      final BotResponse result;
      if (!widget.isEditing) {
        result = await BotService.createBot(
          auth,
          name: _nameCtrl.text,
          username: _normalizeBotUsername(_usernameCtrl.text),
          description: _descCtrl.text,
        );
      } else {
        final commands = _commands
            .where((c) => c.command.text.trim().isNotEmpty)
            .map(
              (c) => BotCommandItem(
                command: c.command.text.trim(),
                description: c.description.text.trim(),
              ),
            )
            .toList();
        final rules = _rules
            .where(
              (r) =>
                  r.trigger.text.trim().isNotEmpty &&
                  r.response.text.trim().isNotEmpty,
            )
            .map(
              (r) => BotAutoReplyRule(
                trigger: r.trigger.text.trim(),
                response: r.response.text.trim(),
              ),
            )
            .toList();

        result = await BotService.updateBotSettings(
          auth,
          widget.existingBot!.id,
          name: _nameCtrl.text,
          description: _descCtrl.text,
          webhookUrl: _webhookCtrl.text,
          webhookSecret: _secretCtrl.text,
          commands: commands,
          autoReplyRules: rules,
          isActive: _isActive,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bot = widget.existingBot;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isEditing
              ? 'Settings • @${bot!.username}'
              : 'Create New Bot',
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (widget.isEditing) ...[
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SwitchListTile(
                  title: const Text('Bot Active'),
                  subtitle: const Text('Enable or pause bot replies & webhooks'),
                  value: _isActive,
                  activeThumbColor: Colors.pinkAccent,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              'Basic Information',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Colors.pinkAccent,
                  ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.next,
              onChanged: (val) {
                if (!widget.isEditing && !_usernameManuallyEdited) {
                  _usernameCtrl.text = _suggestBotUsername(val);
                }
              },
              decoration: _dec('Bot Name', hint: 'Love Helper'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a bot name' : null,
            ),
            if (!widget.isEditing) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _usernameCtrl,
                textInputAction: TextInputAction.next,
                onChanged: (val) {
                  _usernameManuallyEdited = val.trim().isNotEmpty;
                },
                decoration: _dec(
                  'Username',
                  hint: 'love_helper_bot',
                  prefix: '@',
                  helper: 'Auto-filled from Bot Name (5-50 lowercase a-z, 0-9, _, ends with _bot)',
                ),
                validator: (v) {
                  final u = _normalizeBotUsername(v ?? '');
                  if (!RegExp(r'^[a-z0-9_]{5,50}$').hasMatch(u) ||
                      !u.endsWith('_bot')) {
                    return 'Use 5-50 lowercase letters, numbers, or _ ending with _bot';
                  }
                  return null;
                },
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              maxLines: 3,
              decoration: _dec(
                'Description (optional)',
                hint: 'Helps plan dates and reminders',
              ),
            ),
            if (widget.isEditing) ...[
              const SizedBox(height: 22),
              Text(
                'Webhook Configuration',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Colors.pinkAccent,
                    ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _webhookCtrl,
                keyboardType: TextInputType.url,
                decoration: _dec(
                  'Webhook URL',
                  hint: 'https://your-server.com/webhook',
                  helper: 'Must start with https:// (leave empty to clear)',
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.isNotEmpty && !val.startsWith('https://')) {
                    return 'Webhook URL must start with https://';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _secretCtrl,
                decoration: _dec(
                  bot!.hasWebhookSecret
                      ? 'New Webhook Secret (leave blank to keep)'
                      : 'Webhook Secret (optional)',
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Commands',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Colors.pinkAccent,
                        ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _commands.add(_CommandPair(cmd: '/'));
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Command'),
                  ),
                ],
              ),
              if (_commands.isEmpty)
                Text(
                  'No commands yet. Tap "Add Command" to add one.',
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
                ),
              for (var i = 0; i < _commands.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _commands[i].command,
                                decoration: _dec('Command', hint: '/start'),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Colors.redAccent,
                              ),
                              onPressed: () {
                                setState(() {
                                  final removed = _commands.removeAt(i);
                                  removed.dispose();
                                });
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _commands[i].description,
                          decoration: _dec(
                            'Command Description',
                            hint: 'Start bot',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Auto-Reply Rules',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Colors.pinkAccent,
                        ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _rules.add(_RulePair());
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Rule'),
                  ),
                ],
              ),
              if (_rules.isEmpty)
                Text(
                  'No auto-reply rules yet. Tap "Add Rule" to add one.',
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
                ),
              for (var i = 0; i < _rules.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _rules[i].trigger,
                                decoration: _dec('Trigger', hint: '/start'),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Colors.redAccent,
                              ),
                              onPressed: () {
                                setState(() {
                                  final removed = _rules.removeAt(i);
                                  removed.dispose();
                                });
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _rules[i].response,
                          maxLines: 2,
                          decoration: _dec('Response', hint: 'Welcome!'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.pinkAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        widget.isEditing ? 'Save Settings' : 'Create Bot',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
