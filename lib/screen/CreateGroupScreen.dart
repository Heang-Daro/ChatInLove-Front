import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/util/AppBarStyle.dart';
import 'package:love_in_chat/util/BotBadge.dart';

import '../util/AnimatedComponents.dart';
import 'ConversationPage.dart';

const Color _brand = Colors.pinkAccent;
const Duration _debounce = Duration(milliseconds: 300);

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _searchController = TextEditingController();
  final _imagePicker = ImagePicker();

  final List<UserResponse> _selectedMembers = [];
  List<UserResponse> _remoteResults = [];

  XFile? _pickedAvatar;
  Uint8List? _pickedAvatarBytes;

  Timer? _debounceTimer;
  int _searchSequence = 0;
  bool _isSearching = false;
  bool _isSubmitting = false;
  bool _showMemberError = false;
  bool _created = false;

  bool get _hasChanges =>
      !_created &&
      (_nameController.text.trim().isNotEmpty ||
          _descriptionController.text.trim().isNotEmpty ||
          _selectedMembers.isNotEmpty ||
          _pickedAvatar != null);

  bool _isSelected(String userId) =>
      _selectedMembers.any((m) => m.id == userId);

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _nameController.dispose();
    _descriptionController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: error ? Colors.redAccent : _brand,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Extracts unique contacts from existing PRIVATE chats so users can tap
  /// friends immediately without remembering exact usernames.
  List<UserResponse> _existingContacts(
    ConversationProvider provider,
    String selfId,
  ) {
    final seen = <String>{};
    final contacts = <UserResponse>[];
    for (final convo in provider.conversations) {
      if (convo.type != ConversationType.PRIVATE) continue;
      for (final m in convo.members) {
        if (m.leftAt != null) continue;
        final uid = m.userId.trim();
        if (uid.isEmpty || uid == selfId || !seen.add(uid)) continue;
        contacts.add(
          UserResponse(
            id: uid,
            username: m.username,
            email: '',
            profileImageUrl: m.profileImageUrl,
            isBot: m.isBot,
          ),
        );
      }
    }
    return contacts;
  }

  Future<void> _pickGroupPhoto() async {
    final lang = context.read<LanguageProvider>();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: _brand),
              title: Text(lang.tr('choose_from_gallery')),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: _brand),
              title: Text(lang.tr('take_a_photo')),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final picked = await _imagePicker.pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _pickedAvatar = picked;
      _pickedAvatarBytes = bytes;
    });
  }

  void _onSearchChanged(String value) {
    _debounceTimer?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _searchSequence++;
      setState(() {
        _remoteResults = [];
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true);
    _debounceTimer = Timer(_debounce, () => _runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    final sequence = ++_searchSequence;
    final auth = context.read<AuthProvider>();
    final provider = context.read<ConversationProvider>();

    List<UserResponse>? results;
    try {
      results = await provider.searchUsersFuture(auth, query);
    } catch (_) {
      results = null;
    }

    if (!mounted || sequence != _searchSequence) return;
    final selfId = auth.currentUserId?.trim() ?? '';
    setState(() {
      _isSearching = false;
      _remoteResults =
          results?.where((u) => u.id.trim() != selfId).toList() ?? [];
    });
  }

  void _toggleMember(UserResponse user) {
    setState(() {
      if (_isSelected(user.id)) {
        _selectedMembers.removeWhere((m) => m.id == user.id);
      } else {
        _selectedMembers.add(user);
        _showMemberError = false;
      }
    });
  }

  Future<void> _createGroup() async {
    FocusScope.of(context).unfocus();
    final formOk = _formKey.currentState?.validate() ?? false;
    if (_selectedMembers.isEmpty) {
      setState(() => _showMemberError = true);
    }
    if (!formOk || _selectedMembers.isEmpty) return;

    setState(() => _isSubmitting = true);
    final auth = context.read<AuthProvider>();
    final provider = context.read<ConversationProvider>();

    final group = await provider.createGroupConversation(
      auth,
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      memberIds: _selectedMembers.map((m) => m.id).toList(),
    );

    if (!mounted) return;
    if (group == null) {
      setState(() => _isSubmitting = false);
      _toast('Could not create the group. Please try again.', error: true);
      return;
    }

    if (_pickedAvatar != null) {
      await provider.updateGroupAvatar(auth, group.id, _pickedAvatar!);
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);
    _created = true;
    Navigator.of(context).pushReplacement(
      AnimatedPageRoute(
        page: ConversationPage(
          conversationId: group.id,
          chatName: group.name?.trim().isNotEmpty == true
              ? group.name!
              : _nameController.text.trim(),
          avatar: Icons.group_rounded,
          isGroup: true,
        ),
      ),
    );
  }

  Future<void> _confirmDiscard() async {
    final lang = context.read<LanguageProvider>();
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(lang.tr('discard_group_title')),
        content: Text(lang.tr('discard_group_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(lang.tr('keep_editing')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lang.tr('discard')),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final convoProvider = context.watch<ConversationProvider>();
    final lang = context.watch<LanguageProvider>();
    final scheme = Theme.of(context).colorScheme;
    final selfId = auth.currentUserId?.trim() ?? '';

    final query = _searchController.text.trim().toLowerCase();
    final recentContacts = _existingContacts(convoProvider, selfId);

    // Combine matching local contacts + remote search results without duplicates
    final List<UserResponse> visibleUsers;
    if (query.isEmpty) {
      visibleUsers = recentContacts;
    } else {
      final seen = <String>{};
      final combined = <UserResponse>[];
      for (final c in recentContacts) {
        if (c.username.toLowerCase().contains(query) && seen.add(c.id)) {
          combined.add(c);
        }
      }
      for (final r in _remoteResults) {
        if (seen.add(r.id)) combined.add(r);
      }
      visibleUsers = combined;
    }

    return PopScope(
      canPop: !_hasChanges || _isSubmitting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBarStyle.build(title: lang.tr('create_group_title')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _isSubmitting ? null : _createGroup,
                style: FilledButton.styleFrom(
                  backgroundColor: _brand,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.group_add_rounded),
                label: Text(
                  _selectedMembers.isEmpty
                      ? lang.tr('create_group_btn')
                      : '${lang.tr('create_group_btn')} (${_selectedMembers.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: Column(
            children: [
              // Compact Group Avatar + Name + Optional Description header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: _pickGroupPhoto,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                radius: 32,
                                backgroundColor: _brand.withValues(alpha: 0.14),
                                backgroundImage: _pickedAvatarBytes != null
                                    ? MemoryImage(_pickedAvatarBytes!)
                                    : null,
                                child: _pickedAvatarBytes == null
                                    ? const Icon(
                                        Icons.add_a_photo_rounded,
                                        color: _brand,
                                        size: 26,
                                      )
                                    : null,
                              ),
                              if (_pickedAvatarBytes != null)
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: _brand,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: scheme.surface,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.edit_rounded,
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
                          child: TextFormField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: lang.tr('group_name'),
                              hintText: lang.tr('group_name_hint'),
                              filled: true,
                              fillColor: scheme.surfaceContainerHighest
                                  .withValues(alpha: 0.35),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? lang.tr('enter_group_name')
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _descriptionController,
                      maxLines: 1,
                      decoration: InputDecoration(
                        labelText: lang.tr('group_description'),
                        hintText: lang.tr('group_description_hint'),
                        isDense: true,
                        filled: true,
                        fillColor: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.25),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Selected member chips bar
              if (_selectedMembers.isNotEmpty)
                SizedBox(
                  height: 46,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: _selectedMembers.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final m = _selectedMembers[idx];
                      return InputChip(
                        label: Text(
                          m.username,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        avatar: CircleAvatar(
                          backgroundColor: _brand.withValues(alpha: 0.2),
                          backgroundImage: m.profileImageUrl?.isNotEmpty == true
                              ? NetworkImage(resolveFileUrl(m.profileImageUrl!))
                              : null,
                          child: m.profileImageUrl?.isNotEmpty == true
                              ? null
                              : Text(
                                  m.username.isNotEmpty
                                      ? m.username[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: _brand,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                        deleteIconColor: _brand,
                        onDeleted: () => _toggleMember(m),
                      );
                    },
                  ),
                ),

              // Search people bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, color: _brand),
                    suffixIcon: _isSearching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _brand,
                              ),
                            ),
                          )
                        : (_searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                },
                              )
                            : null),
                    hintText: lang.tr('search_people_hint'),
                    isDense: true,
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),

              if (_showMemberError)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      lang.tr('select_member_hint'),
                      style: TextStyle(
                        color: scheme.error,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

              // Section Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    query.isEmpty
                        ? lang.tr('suggested_contacts')
                        : lang.tr('add_members'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),

              // Instant selectable contact list
              Expanded(
                child: visibleUsers.isEmpty
                    ? Center(
                        child: Text(
                          lang.tr('search_people_hint'),
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        itemCount: visibleUsers.length,
                        itemBuilder: (ctx, i) {
                          final user = visibleUsers[i];
                          final selected = _isSelected(user.id);
                          final avatarUrl =
                              user.profileImageUrl?.isNotEmpty == true
                                  ? resolveFileUrl(user.profileImageUrl!)
                                  : null;
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            leading: CircleAvatar(
                              backgroundColor: _brand.withValues(alpha: 0.14),
                              backgroundImage: avatarUrl != null
                                  ? NetworkImage(avatarUrl)
                                  : null,
                              child: avatarUrl == null
                                  ? Text(
                                      user.username.isNotEmpty
                                          ? user.username[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        color: _brand,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                  : null,
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    user.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (user.isBot) const BotBadge(),
                              ],
                            ),
                            trailing: Checkbox(
                              value: selected,
                              activeColor: _brand,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                              onChanged: (_) => _toggleMember(user),
                            ),
                            onTap: () => _toggleMember(user),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
