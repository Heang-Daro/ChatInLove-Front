import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import '../../service/CallOverlayController.dart';
import '../../service/PresenceService.dart';
import '../../util/AnimatedComponents.dart';
import '../../util/ConversationBackgroundTemplates.dart';
import '../../util/conversation_permission_policy.dart';
import '../UserProfileScreen.dart';
import 'BackgroundPickerSheet.dart';

/// Refactored Material 3 Conversation Detail Page (Chat Info).
/// Strictly preserves all Provider bindings, WebRTC call initiation, E2EE status, and group management.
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

  Future<void> _pickAndUploadGroupPhoto() async {
    if (!widget.isGroup || _uploadingGroupPhoto) return;
    final lang = context.read<LanguageProvider>();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: AppColors.primary),
              title: Text(lang.tr('choose_from_gallery')),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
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
        backgroundColor: ok ? AppColors.primary : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text("Edit Chat Title", style: TextStyle(fontWeight: FontWeight.bold)),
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
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                    backgroundColor: success ? AppColors.primary : Colors.redAccent,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text("Save", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Remove Member', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to remove ${member.username} from this group?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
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
                    content: Text(ok ? 'Removed ${member.username}' : 'Failed to remove member'),
                    backgroundColor: ok ? AppColors.primary : Colors.redAccent,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Remove'),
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Permissions · ${member.username}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: InputDecoration(
                        labelText: 'Role',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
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
                      title: const Text('Send Messages', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canSendMessages,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canSendMessages: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Send Media & Voice', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canSendMedia,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canSendMedia: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Add Members', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canAddMembers,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canAddMembers: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Remove Members', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canRemoveMembers,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canRemoveMembers: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Edit Group Info & Background', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canEditGroupInfo,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canEditGroupInfo: v)),
                    ),
                    SwitchListTile(
                      title: const Text('Start Calls', style: TextStyle(fontWeight: FontWeight.w500)),
                      value: perms.canStartCalls,
                      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.primary,
                      onChanged: isSaving ? null : (v) => setSheetState(() => perms = perms.copyWith(canStartCalls: v)),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: isSaving
                            ? null
                            : () async {
                                setSheetState(() => isSaving = true);
                                final auth = context.read<AuthProvider>();
                                final convos = context.read<ConversationProvider>();
                                final ok = await convos.updateMemberPermissions(
                                  auth,
                                  widget.conversationId,
                                  member.userId,
                                  role: selectedRole,
                                  permissions: perms.toJson(),
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(ok ? 'Updated ${member.username} permissions' : 'Failed to update permissions'),
                                      backgroundColor: ok ? AppColors.primary : Colors.redAccent,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                        child: isSaving
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Save Changes', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(isGroup ? "Leave Group" : "Delete Chat", style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Text(
          isGroup
              ? "Are you sure you want to leave ${widget.chatName}? You will no longer receive messages."
              : "Are you sure you want to delete this chat with ${widget.chatName}?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              if (isGroup) {
                final auth = context.read<AuthProvider>();
                final uid = auth.currentUserId?.trim() ?? '';
                if (uid.isNotEmpty) {
                  final convos = context.read<ConversationProvider>();
                  final ok = await convos.removeGroupMember(auth, widget.conversationId, uid);
                  if (!mounted) return;
                  if (!ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Could not leave group"), backgroundColor: Colors.redAccent),
                    );
                    return;
                  }
                }
              }
              if (!mounted) return;
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(isGroup ? "Left group" : "Chat deleted"), behavior: SnackBarBehavior.floating),
              );
            },
            child: Text(isGroup ? "Leave" : "Delete"),
          ),
        ],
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
    if (!ConversationPermissionPolicy.resolve(
      conversation,
      currentUserId: currentUserId,
    ).canStartCalls) {
      return;
    }
    final displayTitle = conversation.name?.isNotEmpty == true ? conversation.name! : widget.chatName;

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
    final colorScheme = Theme.of(context).colorScheme;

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
            ? members.where((m) => m.userId.trim() != currentUserId && m.leftAt == null).firstOrNull
            : null;
        final meForHeader = _currentMember(conversation, currentUserId);
        final canEditGroupHeader = widget.isGroup && (meForHeader?.permissions.canEditGroupInfo ?? true);
        final rawAvatarUrl = widget.isGroup
            ? convoProvider.groupAvatarUrlFor(conversation)
            : otherMember?.profileImageUrl?.trim();
        final profileUrl = (rawAvatarUrl != null && rawAvatarUrl.isNotEmpty)
            ? resolveFileUrl(rawAvatarUrl)
            : null;
        final isOtherOnline = otherMember != null && PresenceService().isOnline(otherMember.userId);
        final lastSeen = otherMember != null ? PresenceService().lastSeenLabel(otherMember.userId) : '';
        final statusText = widget.isGroup
            ? '${members.length} ${lang.tr('members_count')}'
            : (isOtherOnline ? lang.tr('online') : (lastSeen.isNotEmpty ? lastSeen : lang.tr('offline')));

        final activeMembers = members.where((m) => m.leftAt == null).toList();
        final canEditGroupInfo = !widget.isGroup || (meForHeader?.permissions.canEditGroupInfo ?? false);
        final canAddMembers = widget.isGroup && (meForHeader?.permissions.canAddMembers ?? false);
        final myRole = meForHeader?.role.toUpperCase() ?? '';
        final canManageRoles = myRole == 'OWNER' || myRole == 'ADMIN';

        return Scaffold(
          backgroundColor: colorScheme.surfaceContainerLowest,
          body: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // ── 1. Material 3 Pinned SliverAppBar ─────────────────────────
              SliverAppBar(
                pinned: true,
                expandedHeight: 250.0,
                backgroundColor: colorScheme.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 1.0,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
                actions: [
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (val) {
                      if (val == 'clear') {
                        _confirmLeaveOrDelete(widget.isGroup);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'clear',
                        child: Text(
                          widget.isGroup ? 'Leave Group' : 'Delete Chat',
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ),
                    ],
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(height: 38),
                        _ConversationAvatar(
                          profileUrl: profileUrl,
                          fallbackIcon: widget.avatar,
                          isGroup: widget.isGroup,
                          isOnline: isOtherOnline,
                          canEditGroupHeader: canEditGroupHeader,
                          uploadingGroupPhoto: _uploadingGroupPhoto,
                          onEditPhoto: _pickAndUploadGroupPhoto,
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          statusText,
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // ── Main Content Sliver Body ───────────────────────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        children: [
                          // ── 2. 4-Button Quick Action Row ──────────────────
                          Builder(
                            builder: (context) {
                              final canStartCalls =
                                  ConversationPermissionPolicy.resolve(
                                conversation,
                                currentUserId: currentUserId,
                              ).canStartCalls;
                              return Row(
                                children: [
                                  if (canStartCalls) ...[
                                    Expanded(
                                      child: _QuickActionButton(
                                        icon: Icons.call_rounded,
                                        label: "Audio",
                                        color: Colors.green,
                                        onTap: () => _startCall(
                                          context,
                                          conversation,
                                          video: false,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _QuickActionButton(
                                        icon: Icons.videocam_rounded,
                                        label: "Video",
                                        color: Colors.blueAccent,
                                        onTap: () => _startCall(
                                          context,
                                          conversation,
                                          video: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                  ],
                                  Expanded(
                                    child: _QuickActionButton(
                                      icon: Icons.search_rounded,
                                      label: "Search",
                                      color: AppColors.primary,
                                      onTap: () => Navigator.pop(context),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _QuickActionButton(
                                      icon: _isMuted
                                          ? Icons.notifications_off_rounded
                                          : Icons.notifications_active_rounded,
                                      label: _isMuted ? "Unmute" : "Mute",
                                      color: Colors.orangeAccent,
                                      onTap: () {
                                        setState(() => _isMuted = !_isMuted);
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              _isMuted
                                                  ? "Notifications muted"
                                                  : "Notifications unmuted",
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 16),

                          // ── 3. Tabbed Shared Content Card ─────────────────
                          _SharedMediaCard(conversationId: widget.conversationId),
                          const SizedBox(height: 16),

                          // ── 4. Grouped Customization & Privacy Cards ──────
                          _SectionCard(
                            children: [
                              if (widget.isGroup && canEditGroupInfo) ...[
                                _DetailTile(
                                  icon: Icons.add_a_photo_outlined,
                                  title: lang.tr('change_group_photo'),
                                  subtitle: lang.tr('group_photo'),
                                  trailing: _uploadingGroupPhoto
                                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.chevron_right_rounded, size: 20),
                                  onTap: _uploadingGroupPhoto ? null : _pickAndUploadGroupPhoto,
                                ),
                              ],
                              _DetailTile(
                                icon: Icons.edit_outlined,
                                title: "Chat Title",
                                subtitle: displayTitle,
                                trailing: canEditGroupInfo ? const Icon(Icons.mode_edit_outline_rounded, size: 18, color: AppColors.primary) : null,
                                onTap: canEditGroupInfo ? () => _showEditTitleDialog(conversation) : null,
                              ),
                              _DetailTile(
                                icon: Icons.wallpaper_rounded,
                                title: "Chat Background",
                                subtitle: ConversationBackgroundTemplates.describe(conversation.backgroundTemplate),
                                trailing: canEditGroupInfo ? const Icon(Icons.chevron_right_rounded, size: 20) : null,
                                onTap: canEditGroupInfo ? () => _showBackgroundPickerSheet(conversation) : null,
                              ),
                              if (widget.isGroup) ...[
                                _DetailTile(
                                  icon: Icons.info_outline_rounded,
                                  title: "Description",
                                  subtitle: (conversation.description?.isNotEmpty == true) ? conversation.description! : "No group description set.",
                                ),
                              ] else ...[
                                _DetailTile(
                                  icon: Icons.alternate_email_rounded,
                                  title: "Username",
                                  subtitle: "@${(otherMember?.username ?? widget.chatName).replaceAll(' ', '').toLowerCase()}",
                                ),
                                if (otherMember != null)
                                  _DetailTile(
                                    icon: Icons.person_outline_rounded,
                                    title: "View Full Profile",
                                    subtitle: "See cover photo, bio, and options",
                                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                                    onTap: () {
                                      final user = UserResponse(
                                        id: otherMember.userId,
                                        username: otherMember.username,
                                        email: '',
                                        profileImageUrl: otherMember.profileImageUrl,
                                      );
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => UserProfileScreen.visitor(user: user),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                              SwitchListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                                secondary: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.notifications_none_rounded, color: AppColors.primary, size: 20),
                                ),
                                title: const Text("Notifications", style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, height: 1.3)),
                                subtitle: const Text("Message alerts for this chat", style: TextStyle(fontSize: 12, height: 1.35)),
                                value: !_isMuted,
                                activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                                activeThumbColor: AppColors.primary,
                                onChanged: (val) => setState(() => _isMuted = !val),
                              ),
                              const _DetailTile(
                                icon: Icons.lock_outline_rounded,
                                title: "End-to-End Encryption",
                                subtitle: "Messages and media are end-to-end encrypted",
                                trailing: Icon(Icons.verified_user_rounded, color: Colors.green, size: 18),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // ── 5. Members Section (If Group) ─────────────────
                          if (widget.isGroup) ...[
                            _SectionCard(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        "Group Members (${activeMembers.length})",
                                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.primary),
                                      ),
                                      if (canAddMembers)
                                        TextButton.icon(
                                          onPressed: () => _openAddMembersDialog(conversation),
                                          icon: const Icon(Icons.person_add_rounded, size: 18),
                                          label: const Text("Add", style: TextStyle(fontWeight: FontWeight.bold)),
                                        ),
                                    ],
                                  ),
                                ),
                                if (activeMembers.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(16.0),
                                    child: Text("No members in group", style: TextStyle(color: Colors.grey)),
                                  )
                                else
                                  ListView.builder(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: activeMembers.length,
                                    itemBuilder: (context, index) {
                                      final member = activeMembers[index];
                                      final roleUpper = member.role.toUpperCase();
                                      final isOwnerRole = roleUpper == "OWNER";
                                      final isAdminRole = roleUpper == "ADMIN";
                                      final isSelf = member.userId == currentUserId;
                                      final canRemoveThis = !isSelf && !isOwnerRole && (meForHeader?.permissions.canRemoveMembers ?? false);
                                      final canEditThis = !isSelf && !isOwnerRole && canManageRoles;
                                      final memberAvatar = member.profileImageUrl?.trim();
                                      final hasMemberAvatar = memberAvatar != null && memberAvatar.isNotEmpty;
                                      final memberOnline = PresenceService().isOnline(member.userId);
                                      final memberInitial = Text(
                                        member.username.isNotEmpty ? member.username[0].toUpperCase() : "?",
                                        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold),
                                      );

                                      return ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                                        onTap: () {
                                          if (isSelf) {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => const UserProfileScreen.owner(),
                                              ),
                                            );
                                          } else {
                                            final user = UserResponse(
                                              id: member.userId,
                                              username: member.username,
                                              email: '',
                                              profileImageUrl: member.profileImageUrl,
                                            );
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => UserProfileScreen.visitor(user: user),
                                              ),
                                            );
                                          }
                                        },
                                        leading: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            CircleAvatar(
                                              radius: 20,
                                              backgroundColor: AppColors.primary.withValues(alpha: 0.15),
                                              child: hasMemberAvatar
                                                  ? ClipOval(
                                                      child: Image.network(
                                                        resolveFileUrl(memberAvatar),
                                                        width: 40,
                                                        height: 40,
                                                        fit: BoxFit.cover,
                                                        errorBuilder: (context, error, stackTrace) => memberInitial,
                                                      ),
                                                    )
                                                  : memberInitial,
                                            ),
                                            if (memberOnline)
                                              Positioned(
                                                right: 0,
                                                bottom: 0,
                                                child: Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration: BoxDecoration(
                                                    color: Colors.greenAccent.shade700,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(color: Theme.of(context).cardColor, width: 2),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        title: Text(
                                          isSelf ? '${member.username} (You)' : member.username,
                                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                                        ),
                                        subtitle: Text(
                                          isOwnerRole ? "Owner" : (isAdminRole ? "Administrator" : "Member"),
                                          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (isOwnerRole || isAdminRole)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: isOwnerRole ? Colors.amber.withValues(alpha: 0.15) : AppColors.primary.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  isOwnerRole ? "OWNER" : "ADMIN",
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: isOwnerRole ? Colors.amber.shade800 : AppColors.primary,
                                                  ),
                                                ),
                                              ),
                                            if (canEditThis || canRemoveThis)
                                              PopupMenuButton<String>(
                                                icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.grey),
                                                onSelected: (value) {
                                                  if (value == 'permissions') {
                                                    _showMemberPermissionsSheet(member);
                                                  } else if (value == 'remove') {
                                                    _confirmRemoveMember(member);
                                                  }
                                                },
                                                itemBuilder: (_) => [
                                                  if (canEditThis)
                                                    const PopupMenuItem(
                                                      value: 'permissions',
                                                      child: Text('Edit Role & Permissions'),
                                                    ),
                                                  if (canRemoveThis)
                                                    PopupMenuItem(
                                                      value: 'remove',
                                                      child: Text('Remove from Group', style: TextStyle(color: colorScheme.error)),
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

                          // ── 6. Destructive Action Card (Leave / Delete) ──
                          Container(
                            decoration: BoxDecoration(
                              color: colorScheme.error.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: colorScheme.error.withValues(alpha: 0.3)),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _confirmLeaveOrDelete(widget.isGroup),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: colorScheme.error.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          widget.isGroup ? Icons.exit_to_app_rounded : Icons.delete_outline_rounded,
                                          color: colorScheme.error,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          widget.isGroup ? "Leave Group" : "Delete Conversation",
                                          style: TextStyle(
                                            color: colorScheme.error,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14.5,
                                          ),
                                        ),
                                      ),
                                      Icon(Icons.chevron_right_rounded, color: colorScheme.error, size: 20),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Hero Conversation Avatar Widget ─────────────────────────────────────────
class _ConversationAvatar extends StatelessWidget {
  final String? profileUrl;
  final IconData fallbackIcon;
  final bool isGroup;
  final bool isOnline;
  final bool canEditGroupHeader;
  final bool uploadingGroupPhoto;
  final VoidCallback? onEditPhoto;

  const _ConversationAvatar({
    required this.profileUrl,
    required this.fallbackIcon,
    required this.isGroup,
    required this.isOnline,
    required this.canEditGroupHeader,
    required this.uploadingGroupPhoto,
    this.onEditPhoto,
  });

  @override
  Widget build(BuildContext context) {
    const double radius = 48;
    final hasImage = profileUrl != null && profileUrl!.isNotEmpty;

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(
            gradient: AppColors.brandGradient,
            shape: BoxShape.circle,
          ),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              shape: BoxShape.circle,
            ),
            child: ClipOval(
              child: SizedBox(
                width: radius * 2,
                height: radius * 2,
                child: uploadingGroupPhoto
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                      )
                    : (hasImage
                        ? Image.network(
                            profileUrl!,
                            width: radius * 2,
                            height: radius * 2,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              fallbackIcon,
                              size: radius,
                              color: AppColors.primary,
                            ),
                          )
                        : Icon(
                            fallbackIcon,
                            size: radius,
                            color: AppColors.primary,
                          )),
              ),
            ),
          ),
        ),
        if (!isGroup && isOnline)
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: Colors.greenAccent.shade700,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).cardColor,
                  width: 3,
                ),
              ),
            ),
          ),
        if (isGroup && canEditGroupHeader)
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: uploadingGroupPhoto ? null : onEditPhoto,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).cardColor,
                    width: 2.5,
                  ),
                ),
                child: const Icon(
                  Icons.camera_alt_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Quick Action Button Component ───────────────────────────────────────────
class _QuickActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardColor;
    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Theme.of(context).dividerColor.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Tabbed Shared Content Card Component ─────────────────────────────────────
class _SharedMediaCard extends StatefulWidget {
  final String conversationId;

  const _SharedMediaCard({required this.conversationId});

  @override
  State<_SharedMediaCard> createState() => _SharedMediaCardState();
}

class _SharedMediaCardState extends State<_SharedMediaCard> {
  int _selectedCategoryIndex = 0;
  final List<String> _categories = ['Media', 'Files', 'Links', 'Voice'];

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: const Text(
              'Shared Content',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, height: 1.3),
            ),
            trailing: TextButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Opening shared media gallery...'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('See all', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < _categories.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(_categories[i]),
                      selected: _selectedCategoryIndex == i,
                      selectedColor: AppColors.primary.withValues(alpha: 0.18),
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onSelected: (_) => setState(() => _selectedCategoryIndex = i),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 74,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: 4,
              itemBuilder: (context, index) {
                final icons = [
                  Icons.image_outlined,
                  Icons.insert_drive_file_outlined,
                  Icons.link_rounded,
                  Icons.mic_rounded,
                ];
                return Container(
                  width: 74,
                  margin: const EdgeInsets.only(right: 8, bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Icon(
                    icons[_selectedCategoryIndex % icons.length],
                    color: AppColors.primary,
                    size: 26,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ── Grouped Section Container ────────────────────────────────────────────────
class _SectionCard extends StatelessWidget {
  final List<Widget> children;

  const _SectionCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dividerColor = colorScheme.outlineVariant.withValues(alpha: 0.3);

    final List<Widget> dividedChildren = [];
    for (int i = 0; i < children.length; i++) {
      dividedChildren.add(children[i]);
      if (i < children.length - 1) {
        dividedChildren.add(Divider(
          height: 1,
          indent: 56,
          endIndent: 16,
          color: dividerColor,
        ));
      }
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: dividedChildren,
      ),
    );
  }
}

// ── Detail Tile Component ────────────────────────────────────────────────────
class _DetailTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _DetailTile({
    required this.icon,
    this.iconColor = AppColors.primary,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          height: 1.3,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            )
          : null,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

// ── Add Members Dialog Component ─────────────────────────────────────────────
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
          const SnackBar(content: Text('New members added successfully!'), behavior: SnackBarBehavior.floating),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to add members. Try again.'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.person_add_rounded, color: AppColors.primary),
          SizedBox(width: 8),
          Text("Add Members", style: TextStyle(fontWeight: FontWeight.bold)),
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
                prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary),
                suffixIcon: _isSearching
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                      )
                    : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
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
                          activeColor: AppColors.primary,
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
          child: const Text("Cancel"),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _selectedUsers.isEmpty || _isAdding ? null : _submitAddMembers,
          child: _isAdding
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : Text("Add (${_selectedUsers.length})", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
