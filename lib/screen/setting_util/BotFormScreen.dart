import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../model/Response/BotResponse.dart';
import '../../provider/AuthProvider.dart';
import '../../service/BotService.dart';
import '../../theme/app_colors.dart';
import '../../util/BotBadge.dart';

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

/// Refactored Material 3 Bot Configuration & Creation Form.
/// Features a real-time Live Identity Preview header and grouped section cards.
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
  bool _allowCalls = false;
  bool _allowVoice = false;
  bool _allowFiles = true;
  bool _allowGroupInvite = true;
  bool _receiveAllGroupMessages = false;
  bool _usernameManuallyEdited = false;
  bool _saving = false;
  bool _uploadingPhoto = false;
  bool _showToken = false;
  String? _error;
  BotResponse? _currentBot;

  @override
  void initState() {
    super.initState();
    final bot = widget.existingBot;
    _currentBot = bot;
    _nameCtrl = TextEditingController(text: bot?.name ?? '');
    _usernameCtrl = TextEditingController(text: bot?.username ?? '');
    _descCtrl = TextEditingController(text: bot?.description ?? '');
    _webhookCtrl = TextEditingController(text: bot?.webhookUrl ?? '');
    _isActive = bot?.isActive ?? true;
    _allowCalls = bot?.allowCalls ?? false;
    _allowVoice = bot?.allowVoice ?? false;
    _allowFiles = bot?.allowFiles ?? true;
    _allowGroupInvite = bot?.allowGroupInvite ?? true;
    _receiveAllGroupMessages = bot?.receiveAllGroupMessages ?? false;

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
      filled: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  Future<void> _pickAndUploadBotPhoto() async {
    final bot = _currentBot;
    if (bot == null || _uploadingPhoto) return;

    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image must be 5 MB or smaller.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _uploadingPhoto = true);
    try {
      final auth = context.read<AuthProvider>();
      final updated = await BotService.uploadBotProfileImage(
        auth,
        bot.id,
        bytes: bytes,
        filename: picked.name,
      );
      if (!mounted) return;
      setState(() {
        _currentBot = updated;
        _uploadingPhoto = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bot profile photo updated'),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingPhoto = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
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
          allowCalls: _allowCalls,
          allowVoice: _allowVoice,
          allowFiles: _allowFiles,
          allowGroupInvite: _allowGroupInvite,
          receiveAllGroupMessages: _receiveAllGroupMessages,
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
    final bot = _currentBot ?? widget.existingBot;
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.of(context).pop(
          _currentBot != widget.existingBot ? _currentBot : null,
        );
      },
      child: Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          widget.isEditing
              ? 'Bot Settings'
              : 'Create New Bot',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : FilledButton(
                    onPressed: _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    ),
                    child: Text(
                      widget.isEditing ? 'Save' : 'Create',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(color: colorScheme.onErrorContainer, fontSize: 13.5),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ── 1. Live Bot Identity Preview Header ──────────────────────────
            _LiveBotIdentityHeader(
              nameController: _nameCtrl,
              usernameController: _usernameCtrl,
              existingBot: bot,
              isActive: _isActive,
              isEditing: widget.isEditing,
              uploadingPhoto: _uploadingPhoto,
              onChangePhoto: widget.isEditing ? _pickAndUploadBotPhoto : null,
            ),
            const SizedBox(height: 20),

            // ── 2. Bot Identity Group ────────────────────────────────────────
            const _FormSectionLabel(title: 'BOT IDENTITY'),
            const SizedBox(height: 8),
            _FormGroupCard(
              children: [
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
                      helper: '5-50 lowercase a-z, 0-9, _, ends with _bot',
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
              ],
            ),
            const SizedBox(height: 20),

            // ── 3. Bot User ID & Authentication Token (Edit Mode Only) ──────
            if (widget.isEditing && bot != null) ...[
              const _FormSectionLabel(title: 'BOT CREDENTIALS'),
              const SizedBox(height: 8),
              _FormGroupCard(
                children: [
                  if (bot.botUserId.isNotEmpty) ...[
                    Text(
                      'Bot User ID',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              bot.botUserId,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy Bot User ID',
                            icon: const Icon(Icons.copy_rounded, size: 20),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: bot.botUserId),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Bot User ID copied to clipboard'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (bot.botToken != null && bot.botToken!.isNotEmpty) ...[
                    if (bot.botUserId.isNotEmpty) const SizedBox(height: 12),
                    Text(
                      'Bot Token',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _showToken
                                  ? bot.botToken!
                                  : '••••••••••••••••••••••••••••••••',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              _showToken
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                              size: 20,
                            ),
                            onPressed: () =>
                                setState(() => _showToken = !_showToken),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 20),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: bot.botToken!),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Bot token copied to clipboard'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
            ],

            // ── 4. Integration & Permissions Group ──────────────────────────
            if (widget.isEditing) ...[
              const _FormSectionLabel(title: 'INTEGRATION & PERMISSIONS'),
              const SizedBox(height: 8),
              _FormGroupCard(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Bot Active Status', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    subtitle: const Text('Enable or pause auto-replies & webhooks', style: TextStyle(fontSize: 12)),
                    value: _isActive,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),
                  const Divider(height: 20),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Files & Media', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    subtitle: const Text('Users can send files, photos, and documents to this bot', style: TextStyle(fontSize: 12)),
                    value: _allowFiles,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) => setState(() => _allowFiles = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Voice Messages', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    subtitle: const Text('Users can send voice recordings to this bot', style: TextStyle(fontSize: 12)),
                    value: _allowVoice,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) => setState(() => _allowVoice = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Voice & Video Calls', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    subtitle: const Text('Users can start audio or video calls with this bot', style: TextStyle(fontSize: 12)),
                    value: _allowCalls,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) => setState(() => _allowCalls = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow Group Invites', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    subtitle: const Text('Users can invite this bot into group chats', style: TextStyle(fontSize: 12)),
                    value: _allowGroupInvite,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) => setState(() => _allowGroupInvite = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Adaptive Group Mode (Receive all group messages)',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    subtitle: const Text(
                      'Allow this AI bot to read group context and participate adaptively instead of slash commands only.',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _receiveAllGroupMessages,
                    activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.primary,
                    onChanged: (v) =>
                        setState(() => _receiveAllGroupMessages = v),
                  ),
                  const Divider(height: 20),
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
                ],
              ),
              const SizedBox(height: 20),

              // ── 5. Commands Section ───────────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _FormSectionLabel(title: 'COMMANDS'),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _commands.add(_CommandPair(cmd: '/'));
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Command', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_commands.isEmpty)
                Text(
                  'No custom commands configured yet.',
                  style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              for (var i = 0; i < _commands.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ),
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
                            icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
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
                        decoration: _dec('Command Description', hint: 'Start bot'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),

              // ── 6. Auto-Reply Rules Section ──────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _FormSectionLabel(title: 'AUTO-REPLY RULES'),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _rules.add(_RulePair());
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Rule', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_rules.isEmpty)
                Text(
                  'No auto-reply rules configured yet.',
                  style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              for (var i = 0; i < _rules.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _rules[i].trigger,
                              decoration: _dec('Trigger', hint: 'hello'),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.delete_outline_rounded, color: colorScheme.error),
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
                        decoration: _dec('Response', hint: 'Hello! How can I help you?'),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        widget.isEditing ? 'Save Settings' : 'Create Bot',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

// ── Live Bot Identity Preview Header ────────────────────────────────────────
class _LiveBotIdentityHeader extends StatelessWidget {
  final TextEditingController nameController;
  final TextEditingController usernameController;
  final BotResponse? existingBot;
  final bool isActive;
  final bool isEditing;
  final bool uploadingPhoto;
  final VoidCallback? onChangePhoto;

  const _LiveBotIdentityHeader({
    required this.nameController,
    required this.usernameController,
    required this.existingBot,
    required this.isActive,
    this.isEditing = false,
    this.uploadingPhoto = false,
    this.onChangePhoto,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: Listenable.merge([nameController, usernameController]),
      builder: (context, child) {
        final name = nameController.text.trim().isNotEmpty
            ? nameController.text.trim()
            : (existingBot?.name ?? 'Bot Name');
        final username = usernameController.text.trim().isNotEmpty
            ? usernameController.text.trim()
            : (existingBot?.username ?? 'bot_username');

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
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: uploadingPhoto ? null : onChangePhoto,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    BotAvatar(
                      profileImageUrl: existingBot?.profileImageUrl,
                      radius: 26,
                    ),
                    if (isEditing)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colorScheme.surface,
                              width: 1.5,
                            ),
                          ),
                          child: uploadingPhoto
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_rounded,
                                  size: 12,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const BotBadge(),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      username.startsWith('@') ? username : '@$username',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                    if (isEditing && onChangePhoto != null) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: AppColors.primary,
                        ),
                        onPressed: uploadingPhoto ? null : onChangePhoto,
                        icon: uploadingPhoto
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.add_a_photo_outlined,
                                size: 15,
                              ),
                        label: Text(
                          uploadingPhoto ? 'Uploading...' : 'Change Bot Photo',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Form Section Label Component ─────────────────────────────────────────────
class _FormSectionLabel extends StatelessWidget {
  final String title;

  const _FormSectionLabel({required this.title});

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

// ── Form Group Surface Card Container ────────────────────────────────────────
class _FormGroupCard extends StatelessWidget {
  final List<Widget> children;

  const _FormGroupCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
