import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import '../../util/ConversationBackgroundTemplates.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import '../../service/CallOverlayController.dart';
import '../../service/PresenceService.dart';
import '../../util/AnimatedComponents.dart';
import 'BackgroundPickerSheet.dart';

class ConversationDetailPage extends StatefulWidget {
  final String conversationId;
  final String chatName;
  final IconData avatar;
  final bool isGroup;

  const ConversationDetailPage({
    super.key,
    required this.conversationId,
    required this.chatName,
    required this.avatar,
    this.isGroup = false,
  });

  static void navigate(
    BuildContext context, {
    required String conversationId,
    required String chatName,
    required IconData avatar,
    required bool isGroup,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ConversationDetailPage(
          conversationId: conversationId,
          chatName: chatName,
          avatar: avatar,
          isGroup: isGroup,
        ),
      ),
    );
  }

  @override
  State<ConversationDetailPage> createState() => _ConversationDetailPageState();
}

class _ConversationDetailPageState extends State<ConversationDetailPage> {
  final ImagePicker _imagePicker = ImagePicker();
  bool _isMuted = false;
  bool _uploadingGroupPhoto = false;

  Future<void> _pickAndUploadGroupPhoto() async {
    if (!widget.isGroup || _uploadingGroupPhoto) return;
    final lang = context.read<LanguageProvider>();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: Colors.pinkAccent),
              title: Text(lang.tr('choose_from_gallery')),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: Colors.pinkAccent),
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

    setState(() => _uploadingGroupPhoto = true);
    final auth = context.read<AuthProvider>();
    final convoProvider = context.read<ConversationProvider>();
    final ok = await convoProvider.updateGroupAvatar(
      auth,
      widget.conversationId,
      picked,
    );
    if (!mounted) return;
    setState(() => _uploadingGroupPhoto = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? lang.tr('group_photo_updated') : lang.tr('group_photo_failed'),
        ),
        backgroundColor: ok ? Colors.pinkAccent : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.isGroup) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final auth = context.read<AuthProvider>();
        context.read<ConversationProvider>().fetchConversationMembers(
          auth,
          widget.conversationId,
        );
      });
    }
  }

  ConversationMemberResponse? _currentMember(
    ConversationResponse conversation,
    String currentUserId,
  ) {
    return conversation.members
        .where((m) => m.userId == currentUserId && m.leftAt == null)
        .firstOrNull;
  }

  void _showEditTitleDialog(ConversationResponse conversation) {
    final controller = TextEditingController(text: conversation.name ?? widget.chatName);

    AnimatedDialog.show(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, color: Colors.pinkAccent),
            SizedBox(width: 8),
            Text("Edit Chat Title"),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: "Conversation title",
                filled: true,
                fillColor: Colors.pink.withValues(alpha: 0.05),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.pinkAccent, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.pinkAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              final newTitle = controller.text.trim();
              if (newTitle.isEmpty) return;
              Navigator.pop(ctx);

              final authProvider = context.read<AuthProvider>();
              final convoProvider = context.read<ConversationProvider>();
              final success = await convoProvider.updateConversation(
                authProvider,
                widget.conversationId,
                name: newTitle,
              );

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(success ? "Conversation renamed successfully" : "Failed to update title"),
                    backgroundColor: success ? Colors.pinkAccent : Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _openAddMembersDialog(ConversationResponse conversation) {
    showDialog(
      context: context,
      builder: (context) => _AddMembersDialog(
        conversationId: widget.conversationId,
        existingMemberIds: conversation.members
            .where((m) => m.leftAt == null)
            .map((m) => m.userId)
            .toList(),
      ),
    );
  }

  void _showBackgroundPickerSheet(ConversationResponse conversation) {
    BackgroundPickerSheet.show(
      context,
      conversationId: widget.conversationId,
      initialTemplate: conversation.backgroundTemplate,
    );
  }

  void _confirmRemoveMember(ConversationMemberResponse member) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Remove Member'),
        content: Text(
          'Are you sure you want to remove ${member.username} from this group?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = context.read<AuthProvider>();
              final convos = context.read<ConversationProvider>();
              final ok = await convos.removeGroupMember(
                auth,
                widget.conversationId,
                member.userId,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'Removed ${member.username}'
                          : 'Failed to remove member',
                    ),
                    backgroundColor: ok ? Colors.pinkAccent : Colors.redAccent,
                  ),
                );
              }
            },
            child: const Text('Remove', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showMemberPermissionsSheet(ConversationMemberResponse member) {
    String selectedRole = member.role.toUpperCase();
    if (selectedRole != 'ADMIN' && selectedRole != 'MEMBER') {
      selectedRole = 'MEMBER';
    }
    var perms = member.permissions;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Permissions · ${member.username}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: InputDecoration(
                        labelText: 'Role',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'MEMBER', child: Text('MEMBER')),
                        DropdownMenuItem(value: 'ADMIN', child: Text('ADMIN')),
                      ],
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val == null) return;
                              setSheetState(() {
                                selectedRole = val;
                                perms = MemberPermissions.defaultsForRole(val);
                              });
                            },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text('Send Messages'),
                      value: perms.canSendMessages,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () => perms = perms.copyWith(canSendMessages: v),
                            ),
                    ),
                    SwitchListTile(
                      title: const Text('Send Media & Voice'),
                      value: perms.canSendMedia,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () => perms = perms.copyWith(canSendMedia: v),
                            ),
                    ),
                    SwitchListTile(
                      title: const Text('Add Members'),
                      value: perms.canAddMembers,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () => perms = perms.copyWith(canAddMembers: v),
                            ),
                    ),
                    SwitchListTile(
                      title: const Text('Remove Members'),
                      value: perms.canRemoveMembers,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () =>
                                  perms = perms.copyWith(canRemoveMembers: v),
                            ),
                    ),
                    SwitchListTile(
                      title: const Text('Edit Group Info & Background'),
                      value: perms.canEditGroupInfo,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () =>
                                  perms = perms.copyWith(canEditGroupInfo: v),
                            ),
                    ),
                    SwitchListTile(
                      title: const Text('Start Calls'),
                      value: perms.canStartCalls,
                      activeTrackColor: Colors.pinkAccent,
                      onChanged: isSaving
                          ? null
                          : (v) => setSheetState(
                              () => perms = perms.copyWith(canStartCalls: v),
                            ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.pinkAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                setSheetState(() => isSaving = true);
                                final auth = context.read<AuthProvider>();
                                final convos = context
                                    .read<ConversationProvider>();
                                final ok = await convos
                                    .updateMemberPermissions(
                                      auth,
                                      widget.conversationId,
                                      member.userId,
                                      role: selectedRole,
                                      permissions: perms.toJson(),
                                    );
                                if (ctx.mounted) {
                                  Navigator.pop(ctx);
                                }
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Updated ${member.username} permissions'
                                            : 'Failed to update permissions',
                                      ),
                                      backgroundColor: ok
                                          ? Colors.pinkAccent
                                          : Colors.redAccent,
                                    ),
                                  );
                                }
                              },
                        child: isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Save Changes',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _confirmLeaveOrDelete(bool isGroup) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(isGroup ? "Leave Group" : "Delete Chat"),
        content: Text(
          isGroup
              ? "Are you sure you want to leave ${widget.chatName}? You will no longer receive messages."
              : "Are you sure you want to delete this chat with ${widget.chatName}?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              Navigator.pop(ctx); // Close dialog
              if (isGroup) {
                final auth = context.read<AuthProvider>();
                final uid = auth.currentUserId?.trim() ?? '';
                if (uid.isNotEmpty) {
                  final convos = context.read<ConversationProvider>();
                  final ok = await convos.removeGroupMember(
                    auth,
                    widget.conversationId,
                    uid,
                  );
                  if (!mounted) return;
                  if (!ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Could not leave group"),
                        backgroundColor: Colors.redAccent,
                      ),
                    );
                    return;
                  }
                }
              }
              if (!mounted) return;
              Navigator.pop(context); // Return from detail page
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isGroup ? "Left group" : "Chat deleted"),
                ),
              );
            },
            child: Text(
              isGroup ? "Leave" : "Delete",
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(30),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.pink.shade50,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.pinkAccent, size: 22),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionCard({required List<Widget> children}) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  void _startCall(
    BuildContext context,
    ConversationResponse conversation, {
    required bool video,
  }) {
    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    final currentUserId = auth.currentUserId ?? '';
    final displayTitle = conversation.name?.isNotEmpty == true
        ? conversation.name!
        : widget.chatName;

    if (widget.isGroup) {
      final activeCall = convos.activeGroupCalls.values
          .where((c) => c.conversationId == widget.conversationId)
          .firstOrNull;
      if (activeCall != null) {
        final callerMember = conversation.members
            .where((m) => m.userId == activeCall.callerUserId)
            .firstOrNull;
        CallOverlayController.showGroupCall(
          context: context,
          conversationId: widget.conversationId,
          groupName: displayTitle,
          isVideo: activeCall.isVideo,
          localUserId: currentUserId,
          callerUserId: activeCall.callerUserId,
          callerUsername: callerMember?.username ?? activeCall.callerUserId,
          callSessionId: activeCall.callSessionId,
        );
        return;
      }

      final memberUserIds = conversation.members
          .where((m) => m.userId != currentUserId && m.leftAt == null)
          .map((m) => m.userId)
          .toList();

      CallOverlayController.showGroupCall(
        context: context,
        conversationId: widget.conversationId,
        groupName: displayTitle,
        isVideo: video,
        localUserId: currentUserId,
        memberUserIds: memberUserIds,
      );
    } else {
      final other = conversation.members
          .where((m) => m.userId != currentUserId && m.leftAt == null)
          .firstOrNull;
      if (other == null) return;

      CallOverlayController.showCall(
        context: context,
        remoteUserId: other.userId,
        remoteName: other.username,
        conversationId: widget.conversationId,
        isVideo: video,
        signalingService: convos.callSignaling,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.read<AuthProvider>().currentUserId?.trim() ?? '';

    return Consumer<ConversationProvider>(
      builder: (context, convoProvider, child) {
        final conversation = convoProvider.conversations.firstWhere(
          (c) => c.id == widget.conversationId,
          orElse: () => ConversationResponse(
            id: widget.conversationId,
            type: widget.isGroup ? ConversationType.GROUP : ConversationType.PRIVATE,
            name: widget.chatName,
            members: const [],
          ),
        );

        final lang = context.watch<LanguageProvider>();
        final members = conversation.members;
        final displayTitle = conversation.name?.isNotEmpty == true
            ? conversation.name!
            : widget.chatName;
        final otherMember = !widget.isGroup
            ? members
                .where((m) => m.userId.trim() != currentUserId && m.leftAt == null)
                .firstOrNull
            : null;
        final meForHeader = _currentMember(conversation, currentUserId);
        final canEditGroupHeader = widget.isGroup &&
            (meForHeader?.permissions.canEditGroupInfo ?? true);
        final rawAvatarUrl = widget.isGroup
            ? convoProvider.groupAvatarUrlFor(conversation)
            : otherMember?.profileImageUrl?.trim();
        final profileUrl = (rawAvatarUrl != null && rawAvatarUrl.isNotEmpty)
            ? resolveFileUrl(rawAvatarUrl)
            : null;
        final hasProfileImage = profileUrl != null && profileUrl.isNotEmpty;
        final isOtherOnline =
            otherMember != null && PresenceService().isOnline(otherMember.userId);
        final lastSeen = otherMember != null
            ? PresenceService().lastSeenLabel(otherMember.userId)
            : '';
        final statusText = widget.isGroup
            ? '${members.length} ${lang.tr('members_count')}'
            : (isOtherOnline
                ? lang.tr('online')
                : (lastSeen.isNotEmpty ? lastSeen : lang.tr('offline')));

        return Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: CustomScrollView(
            slivers: [
              // Telegram/Messenger style SliverAppBar
              SliverAppBar(
                expandedHeight: 256.0,
                pinned: true,
                backgroundColor: Colors.pinkAccent,
                iconTheme: const IconThemeData(color: Colors.white),
                flexibleSpace: FlexibleSpaceBar(
                  centerTitle: true,
                  titlePadding: const EdgeInsets.only(bottom: 14, left: 48, right: 48),
                  title: Text(
                    displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  background: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFFF5E99),
                              Color(0xFFEC1B78),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 56,
                        child: Column(
                          children: [
                            GestureDetector(
                              onTap: canEditGroupHeader
                                  ? _pickAndUploadGroupPhoto
                                  : null,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.18),
                                          blurRadius: 16,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: CircleAvatar(
                                      radius: 46,
                                      backgroundColor: Colors.pink.shade100,
                                      child: _uploadingGroupPhoto
                                          ? const CircularProgressIndicator(
                                              color: Colors.pinkAccent,
                                            )
                                          : hasProfileImage
                                              ? ClipOval(
                                                  child: Image.network(
                                                    profileUrl,
                                                    width: 92,
                                                    height: 92,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, _, _) => Icon(
                                                      widget.avatar,
                                                      size: 46,
                                                      color: Colors.pinkAccent,
                                                    ),
                                                  ),
                                                )
                                              : Icon(
                                                  widget.avatar,
                                                  size: 46,
                                                  color: Colors.pinkAccent,
                                                ),
                                    ),
                                  ),
                                  if (canEditGroupHeader)
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: Colors.pinkAccent,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 2,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.camera_alt_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!widget.isGroup && isOtherOnline) ...[
                                    const Icon(
                                      Icons.circle,
                                      color: Colors.greenAccent,
                                      size: 8,
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Text(
                                    statusText,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Builder(
                  builder: (context) {
                    final me = _currentMember(conversation, currentUserId);
                    final canStartCalls =
                        !widget.isGroup || (me?.permissions.canStartCalls ?? true);
                    final canEditGroupInfo =
                        !widget.isGroup ||
                        (me?.permissions.canEditGroupInfo ?? false);
                    final canAddMembers =
                        widget.isGroup &&
                        (me?.permissions.canAddMembers ?? false);
                    final myRole = me?.role.toUpperCase() ?? '';
                    final canManageRoles =
                        myRole == 'OWNER' || myRole == 'ADMIN';
                    final activeMembers = members
                        .where((m) => m.leftAt == null)
                        .toList();

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 16.0,
                      ),
                      child: Column(
                        children: [
                          // Quick Action Buttons
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              if (canStartCalls) ...[
                                _buildQuickActionButton(
                                  icon: Icons.call_outlined,
                                  label: "Audio",
                                  onTap: () => _startCall(
                                    context,
                                    conversation,
                                    video: false,
                                  ),
                                ),
                                _buildQuickActionButton(
                                  icon: Icons.videocam_outlined,
                                  label: "Video",
                                  onTap: () => _startCall(
                                    context,
                                    conversation,
                                    video: true,
                                  ),
                                ),
                              ],
                          _buildQuickActionButton(
                            icon: _isMuted
                                ? Icons.notifications_off_outlined
                                : Icons.notifications_none_outlined,
                            label: _isMuted ? "Unmute" : "Mute",
                            onTap: () {
                              setState(() => _isMuted = !_isMuted);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    _isMuted
                                        ? "Notifications muted"
                                        : "Notifications unmuted",
                                  ),
                                ),
                              );
                            },
                          ),
                          _buildQuickActionButton(
                            icon: Icons.search_rounded,
                            label: "Search",
                            onTap: () {
                              Navigator.pop(context); // Go back to chat
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Group Info / Description Card
                      _buildSectionCard(
                        children: [
                          if (widget.isGroup && canEditGroupInfo) ...[
                            ListTile(
                              leading: const Icon(
                                Icons.add_a_photo_outlined,
                                color: Colors.pinkAccent,
                              ),
                              title: Text(lang.tr('change_group_photo')),
                              subtitle: Text(lang.tr('group_photo')),
                              trailing: _uploadingGroupPhoto
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.pinkAccent,
                                      ),
                                    )
                                  : const Icon(Icons.chevron_right_rounded),
                              onTap: _uploadingGroupPhoto
                                  ? null
                                  : _pickAndUploadGroupPhoto,
                            ),
                            const Divider(height: 1),
                          ],
                          ListTile(
                            leading: const Icon(Icons.edit_outlined, color: Colors.pinkAccent),
                            title: const Text("Chat Title"),
                            subtitle: Text(
                              conversation.name?.isNotEmpty == true
                                  ? conversation.name!
                                  : widget.chatName,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            trailing: canEditGroupInfo
                                ? const Icon(
                                    Icons.mode_edit_outline_rounded,
                                    size: 20,
                                    color: Colors.pinkAccent,
                                  )
                                : null,
                            onTap: canEditGroupInfo
                                ? () => _showEditTitleDialog(conversation)
                                : null,
                          ),
                          const Divider(height: 1, indent: 56),
                          ListTile(
                            leading: const Icon(
                              Icons.wallpaper_rounded,
                              color: Colors.pinkAccent,
                            ),
                            title: const Text("Chat Background"),
                            subtitle: Text(
                              ConversationBackgroundTemplates.describe(
                                conversation.backgroundTemplate,
                              ),
                            ),
                            trailing: canEditGroupInfo
                                ? const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 16,
                                    color: Colors.pinkAccent,
                                  )
                                : null,
                            onTap: canEditGroupInfo
                                ? () => _showBackgroundPickerSheet(conversation)
                                : null,
                          ),
                          const Divider(height: 1, indent: 56),
                          if (widget.isGroup) ...[
                            ListTile(
                              leading: const Icon(Icons.info_outline, color: Colors.pinkAccent),
                              title: const Text("Description"),
                              subtitle: Text(
                                (conversation.description != null &&
                                        conversation.description!.isNotEmpty)
                                    ? conversation.description!
                                    : "No description set for this group.",
                                style: const TextStyle(color: Colors.black87),
                              ),
                            ),
                            const Divider(height: 1, indent: 56),
                          ] else ...[
                            ListTile(
                              leading: const Icon(Icons.alternate_email, color: Colors.pinkAccent),
                              title: const Text("Username"),
                              subtitle: Text(
                                "@${(otherMember?.username ?? widget.chatName).replaceAll(' ', '').toLowerCase()}",
                              ),
                            ),
                            const Divider(height: 1, indent: 56),
                          ],
                          SwitchListTile(
                            secondary: const Icon(Icons.notifications_active_outlined,
                                color: Colors.pinkAccent),
                            title: const Text("Notifications"),
                            value: !_isMuted,
                            activeTrackColor: Colors.pinkAccent,
                            onChanged: (val) {
                              setState(() => _isMuted = !val);
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Members Section (If Group)
                      if (widget.isGroup) ...[
                        _buildSectionCard(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Group Members (${activeMembers.length})",
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.pinkAccent,
                                    ),
                                  ),
                                  if (canAddMembers)
                                    TextButton.icon(
                                      onPressed: () =>
                                          _openAddMembersDialog(conversation),
                                      icon: const Icon(
                                        Icons.person_add,
                                        size: 18,
                                        color: Colors.pinkAccent,
                                      ),
                                      label: const Text(
                                        "Add",
                                        style: TextStyle(
                                          color: Colors.pinkAccent,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (activeMembers.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Text(
                                  "No member list available",
                                  style: TextStyle(color: Colors.grey),
                                ),
                              )
                            else
                              ListView.separated(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: activeMembers.length,
                                separatorBuilder: (_, _) => const Divider(height: 1, indent: 68),
                                itemBuilder: (context, index) {
                                  final member = activeMembers[index];
                                  final roleUpper = member.role.toUpperCase();
                                  final isOwner = roleUpper == "OWNER";
                                  final isAdmin = roleUpper == "ADMIN";
                                  final isSelf = member.userId == currentUserId;
                                  final canRemoveThis =
                                      !isSelf &&
                                      !isOwner &&
                                      (me?.permissions.canRemoveMembers ??
                                          false);
                                  final canEditThis =
                                      !isSelf && !isOwner && canManageRoles;
                                  final memberAvatar = member.profileImageUrl?.trim();
                                  final hasMemberAvatar =
                                      memberAvatar != null && memberAvatar.isNotEmpty;
                                  final memberOnline =
                                      PresenceService().isOnline(member.userId);
                                  final memberInitial = Text(
                                    member.username.isNotEmpty
                                        ? member.username[0].toUpperCase()
                                        : "?",
                                    style: const TextStyle(
                                      color: Colors.pinkAccent,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  );

                                  return ListTile(
                                    leading: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: Colors.pink.shade100,
                                          child: hasMemberAvatar
                                              ? ClipOval(
                                                  child: Image.network(
                                                    memberAvatar,
                                                    width: 40,
                                                    height: 40,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) =>
                                                        memberInitial,
                                                  ),
                                                )
                                              : memberInitial,
                                        ),
                                        if (memberOnline)
                                          Positioned(
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              width: 11,
                                              height: 11,
                                              decoration: BoxDecoration(
                                                color: Colors.greenAccent.shade700,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.white,
                                                  width: 2,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    title: Text(
                                      isSelf
                                          ? '${member.username} (You)'
                                          : member.username,
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      isOwner
                                          ? "Owner"
                                          : (isAdmin ? "Administrator" : "Member"),
                                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isOwner || isAdmin)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isOwner
                                                  ? Colors.amber.shade50
                                                  : Colors.pink.shade50,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              isOwner ? "OWNER" : "ADMIN",
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: isOwner
                                                    ? Colors.amber.shade800
                                                    : Colors.pinkAccent,
                                              ),
                                            ),
                                          ),
                                        if (canEditThis || canRemoveThis)
                                          PopupMenuButton<String>(
                                            icon: const Icon(
                                              Icons.more_vert,
                                              size: 20,
                                              color: Colors.grey,
                                            ),
                                            onSelected: (value) {
                                              if (value == 'permissions') {
                                                _showMemberPermissionsSheet(
                                                  member,
                                                );
                                              } else if (value == 'remove') {
                                                _confirmRemoveMember(member);
                                              }
                                            },
                                            itemBuilder: (_) => [
                                              if (canEditThis)
                                                const PopupMenuItem(
                                                  value: 'permissions',
                                                  child: Text(
                                                    'Edit Role & Permissions',
                                                  ),
                                                ),
                                              if (canRemoveThis)
                                                const PopupMenuItem(
                                                  value: 'remove',
                                                  child: Text(
                                                    'Remove from Group',
                                                    style: TextStyle(
                                                      color: Colors.redAccent,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Shared Media / Links / Files Section (Telegram / Messenger style)
                      _buildSectionCard(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.perm_media_outlined, color: Colors.pinkAccent),
                            title: const Text("Shared Media & Files"),
                            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                            onTap: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text("Shared media coming soon")),
                              );
                            },
                          ),
                          const Divider(height: 1, indent: 56),
                          ListTile(
                            leading: const Icon(Icons.lock_outline, color: Colors.pinkAccent),
                            title: const Text("Encryption"),
                            subtitle: const Text("Messages are end-to-end encrypted"),
                            trailing: const Icon(Icons.verified_user, color: Colors.green, size: 20),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // Leave / Delete Action
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => _confirmLeaveOrDelete(widget.isGroup),
                          icon: Icon(
                            widget.isGroup ? Icons.exit_to_app : Icons.delete_outline,
                          ),
                          label: Text(
                            widget.isGroup ? "Leave Group" : "Delete Conversation",
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),

                      const SizedBox(height: 30),
                    ],
                  ),
                );
              },
            ),
          ),
            ],
          ),
        );
      },
    );
  }
}

class _AddMembersDialog extends StatefulWidget {
  final String conversationId;
  final List<String> existingMemberIds;

  const _AddMembersDialog({
    required this.conversationId,
    required this.existingMemberIds,
  });

  @override
  State<_AddMembersDialog> createState() => _AddMembersDialogState();
}

class _AddMembersDialogState extends State<_AddMembersDialog> {
  final _searchController = TextEditingController();
  final List<UserResponse> _selectedUsers = [];
  List<UserResponse> _searchResults = [];
  bool _isSearching = false;
  bool _isAdding = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final convoProvider = Provider.of<ConversationProvider>(context, listen: false);

    final results = await convoProvider.searchUsersFuture(authProvider, query);

    if (mounted) {
      setState(() {
        _searchResults = results
            .where((u) => !widget.existingMemberIds.contains(u.id))
            .toList();
        _isSearching = false;
      });
    }
  }

  void _toggleUser(UserResponse user) {
    setState(() {
      if (_selectedUsers.any((u) => u.id == user.id)) {
        _selectedUsers.removeWhere((u) => u.id == user.id);
      } else {
        _selectedUsers.add(user);
      }
    });
  }

  void _submitAddMembers() async {
    if (_selectedUsers.isEmpty) return;

    setState(() => _isAdding = true);

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final convoProvider = Provider.of<ConversationProvider>(context, listen: false);

    final newIds = _selectedUsers.map((u) => u.id).toList();
    final success = await convoProvider.addMembersToGroup(
      authProvider,
      widget.conversationId,
      newIds,
    );

    if (mounted) {
      setState(() => _isAdding = false);
      if (success) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('New members added successfully!')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to add members. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.person_add, color: Colors.pinkAccent),
          SizedBox(width: 8),
          Text("Add Members"),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: "Search username...",
                prefixIcon: const Icon(Icons.search, color: Colors.pinkAccent),
                suffixIcon: _isSearching
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.pinkAccent,
                        ),
                      )
                    : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: _searchResults.isEmpty
                  ? Center(
                      child: Text(
                        _searchController.text.isEmpty
                            ? "Type to search users"
                            : "No new users found",
                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _searchResults.length,
                      itemBuilder: (context, index) {
                        final user = _searchResults[index];
                        final isSelected = _selectedUsers.any((u) => u.id == user.id);

                        return CheckboxListTile(
                          activeColor: Colors.pinkAccent,
                          title: Text(user.username),
                          value: isSelected,
                          onChanged: (_) => _toggleUser(user),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Cancel", style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.pinkAccent),
          onPressed: _selectedUsers.isEmpty || _isAdding ? null : _submitAddMembers,
          child: _isAdding
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : Text(
                  "Add (${_selectedUsers.length})",
                  style: const TextStyle(color: Colors.white),
                ),
        ),
      ],
    );
  }
}
