import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../model/Response/ConversationResponse.dart';
import '../model/Response/UserResponse.dart';
import '../model/emun/MessageType.dart';
import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../service/ProfileShareService.dart';

Future<void> showShareProfileBottomSheet(
  BuildContext context, {
  UserResponse? userOverride,
  String? shareToken,
}) async {
  final auth = context.read<AuthProvider>();
  final user = userOverride ?? auth.currentUser;
  if (user == null) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _ShareProfileBottomSheet(
      user: user,
      shareToken: shareToken,
    ),
  );
}

class _ShareProfileBottomSheet extends StatefulWidget {
  final UserResponse user;
  final String? shareToken;

  const _ShareProfileBottomSheet({
    required this.user,
    this.shareToken,
  });

  @override
  State<_ShareProfileBottomSheet> createState() =>
      _ShareProfileBottomSheetState();
}

class _ShareProfileBottomSheetState extends State<_ShareProfileBottomSheet> {
  final Set<String> _selectedConversationIds = <String>{};
  String _searchQuery = '';
  bool _sendingInApp = false;

  String get _effectiveToken {
    final t = widget.shareToken?.trim() ?? '';
    if (t.isNotEmpty) return t;
    if (widget.user.username.trim().isNotEmpty) {
      return widget.user.username.trim();
    }
    return widget.user.id;
  }

  String get _shareUrl => ProfileShareService.buildShareUrl(_effectiveToken);

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _shareUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Profile link copied to clipboard'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _shareExternally() async {
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Connect with @${widget.user.username} on ChatInLove: $_shareUrl',
        subject: 'ChatInLove Profile - @${widget.user.username}',
      ),
    );
  }

  Future<void> _sendToSelectedChats() async {
    if (_selectedConversationIds.isEmpty || _sendingInApp) return;
    setState(() => _sendingInApp = true);

    final auth = context.read<AuthProvider>();
    final convoProvider = context.read<ConversationProvider>();
    final payload = ProfileShareService.encodeProfileMessage(
      user: widget.user,
      shareToken: _effectiveToken,
    );

    int sentCount = 0;
    for (final convoId in _selectedConversationIds) {
      final ok = await convoProvider.sendMessage(
        auth,
        convoId,
        payload,
        type: MessageType.TEXT,
      );
      if (ok) sentCount++;
    }

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sentCount > 0
              ? 'Shared profile to $sentCount chat${sentCount == 1 ? '' : 's'}'
              : 'Could not share profile. Please try again.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _conversationTitle(
    ConversationResponse convo,
    String myUserId,
  ) {
    if (convo.name != null && convo.name!.trim().isNotEmpty) {
      return convo.name!.trim();
    }
    final other = convo.members
        .where((m) => m.userId != myUserId)
        .firstOrNull;
    return other?.username.trim().isNotEmpty == true
        ? other!.username.trim()
        : 'Conversation';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final convoProvider = context.watch<ConversationProvider>();
    final myUserId = auth.currentUserId?.trim() ?? '';
    final colors = Theme.of(context).colorScheme;
    final avatarUrl = widget.user.profileImageUrl?.isNotEmpty == true
        ? resolveFileUrl(widget.user.profileImageUrl!)
        : null;

    final query = _searchQuery.trim().toLowerCase();
    final chats = convoProvider.conversations.where((c) {
      if (query.isEmpty) return true;
      return _conversationTitle(c, myUserId).toLowerCase().contains(query);
    }).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.pinkAccent.withValues(alpha: 0.14),
                    backgroundImage:
                        avatarUrl != null ? NetworkImage(avatarUrl) : null,
                    child: avatarUrl == null
                        ? Text(
                            widget.user.username.isNotEmpty
                                ? widget.user.username[0].toUpperCase()
                                : 'U',
                            style: const TextStyle(
                              color: Colors.pinkAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Share Profile',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '@${widget.user.username}',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Share via Link / Other Apps',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _shareUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _copyLink,
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('Copy Link'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _shareExternally,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.pinkAccent,
                            ),
                            icon: const Icon(Icons.ios_share_rounded, size: 18),
                            label: const Text('Share App'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Share in ChatInLove',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: 'Search chats...',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: chats.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            'No conversations available',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: chats.length,
                        itemBuilder: (ctx, index) {
                          final convo = chats[index];
                          final title = _conversationTitle(convo, myUserId);
                          final selected =
                              _selectedConversationIds.contains(convo.id);
                          return CheckboxListTile(
                            value: selected,
                            activeColor: Colors.pinkAccent,
                            title: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            secondary: CircleAvatar(
                              backgroundColor:
                                  Colors.pinkAccent.withValues(alpha: 0.14),
                              child: Text(
                                title.isNotEmpty ? title[0].toUpperCase() : 'C',
                                style: const TextStyle(
                                  color: Colors.pinkAccent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedConversationIds.add(convo.id);
                                } else {
                                  _selectedConversationIds.remove(convo.id);
                                }
                              });
                            },
                          );
                        },
                      ),
              ),
              if (_selectedConversationIds.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _sendingInApp ? null : _sendToSelectedChats,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.pinkAccent,
                    ),
                    icon: _sendingInApp
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                    label: Text(
                      'Send to ${_selectedConversationIds.length} chat${_selectedConversationIds.length == 1 ? '' : 's'}',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
