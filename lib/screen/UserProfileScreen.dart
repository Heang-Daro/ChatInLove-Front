import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationStatus.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/BotBadge.dart';
import '../util/SaveAccountPromptHelper.dart';
import '../util/conversation_permission_policy.dart';
import '../widget/user_qr_sheet.dart';
import 'ConversationPage.dart';
import 'setting_util/AccountSwitcherScreen.dart';
import 'setting_util/account_settings_screen.dart';
import 'setting_util/notification_settings_screen.dart';
import 'setting_util/privacy_security_screen.dart';

/// Redesigned Modern Telegram/iOS Style Profile Screen.
/// Supports both Owner view (editable profile + settings) and Visitor view (contacts).
class UserProfileScreen extends StatefulWidget {
  final UserResponse? user;
  final bool isOwner;

  const UserProfileScreen({
    super.key,
    this.user,
    this.isOwner = false,
  });

  const UserProfileScreen.visitor({
    super.key,
    required UserResponse user,
  })  : user = user,
        isOwner = false;

  const UserProfileScreen.owner({super.key})
      : user = null,
        isOwner = true;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _uploadingProfile = false;
  bool _uploadingForeground = false;
  bool _sendingMessage = false;
  bool _requestSent = false;
  bool _notificationsEnabled = true;
  bool _isMuted = false;

  @override
  void initState() {
    super.initState();
    if (widget.isOwner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<AuthProvider>().refreshProfile();
      });
    }
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          backgroundColor: error ? Colors.redAccent : AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
  }

  Future<ImageSource?> _chooseSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: AppColors.primary),
                title: const Text('Choose from gallery', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
                title: const Text('Take a photo', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickAndUpload({required bool foreground}) async {
    if (_uploadingProfile || _uploadingForeground) return;

    final source = await _chooseSource();
    if (source == null || !mounted) return;

    XFile? image;
    try {
      image = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: foreground ? 1600 : 1024,
      );
    } catch (_) {
      _toast(
        'Could not access ${source == ImageSource.camera ? 'camera' : 'photos'}. Check permissions in Settings.',
        error: true,
      );
      return;
    }
    if (image == null || !mounted) return;

    setState(() => foreground ? _uploadingForeground = true : _uploadingProfile = true);

    String? error;
    try {
      error = await context.read<AuthProvider>().uploadUserImage(image, foreground: foreground);
    } catch (_) {
      error = 'Upload failed. Check connection and try again.';
    }

    if (!mounted) return;
    setState(() => foreground ? _uploadingForeground = false : _uploadingProfile = false);
    _toast(
      error ?? (foreground ? 'Cover updated' : 'Profile photo updated'),
      error: error != null,
    );
  }

  Future<void> _confirmLogout() async {
    final auth = context.read<AuthProvider>();
    await promptSaveAccountIfNeeded(context, auth: auth);
    if (!mounted) return;

    final lang = context.read<LanguageProvider>();
    final convos = context.read<ConversationProvider>();
    final chatRepo = context.read<ChatRepository>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(lang.tr('log_out_title'), style: const TextStyle(fontWeight: FontWeight.bold, height: 1.35)),
        content: Text(lang.tr('log_out_body'), style: const TextStyle(height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(lang.tr('cancel'), style: const TextStyle(height: 1.35)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lang.tr('log_out'), style: const TextStyle(height: 1.35)),
          ),
        ],
      ),
    );
    if (ok == true) {
      convos.resetForAccountSwitch();
      await chatRepo.clearLocalData();
      await auth.logout();
    }
  }

  Future<void> _sendMessage(UserResponse user) async {
    if (_sendingMessage || _requestSent) return;
    setState(() => _sendingMessage = true);

    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();

    ConversationResponse? conversation;
    try {
      conversation = await convos.createPrivateConversation(auth, user.id);
    } catch (_) {
      conversation = null;
    }

    if (!mounted) return;
    setState(() => _sendingMessage = false);

    if (conversation == null) {
      _toast('Could not open chat. Please check connection.', error: true);
      return;
    }

    if (conversation.status == ConversationStatus.PENDING) {
      setState(() => _requestSent = true);
      _toast('Request sent to ${user.username}.');
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConversationPage(
          conversationId: conversation!.id,
          chatName: user.displayName ?? user.username,
          avatar: Icons.person,
          isGroup: false,
        ),
      ),
    );
  }

  Future<void> _startCall(UserResponse user, bool isVideo) async {
    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    try {
      final conversation = await convos.createPrivateConversation(auth, user.id);
      if (conversation == null) {
        _toast('Could not start call. Check connection.', error: true);
        return;
      }
      final perms = ConversationPermissionPolicy.resolve(
        conversation,
        currentUserId: auth.currentUserId ?? '',
      );
      if (!perms.canStartCalls) {
        _toast(
          perms.callBlockedMessage ??
              'You do not have permission to start a call.',
          error: true,
        );
        return;
      }
      if (!mounted) return;
      CallOverlayController.showCall(
        context: context,
        remoteUserId: user.id,
        remoteName: user.displayName ?? user.username,
        conversationId: conversation.id,
        isVideo: isVideo,
        signalingService: convos.callSignaling,
      );
    } catch (e) {
      _toast('Could not initiate call: $e', error: true);
    }
  }

  void _openImage(String? url, String heroTag) {
    if (url == null || url.isEmpty) return;
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black87,
        barrierDismissible: true,
        pageBuilder: (_, __, ___) => _ImageViewer(url: url, heroTag: heroTag),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final auth = context.watch<AuthProvider>();
    final user = widget.isOwner ? auth.currentUser : widget.user;

    final displayName = user?.displayName ??
        (user?.username.trim().isNotEmpty == true ? user!.username : null) ??
        (widget.isOwner ? lang.tr('my_profile') : lang.tr('contact'));
    final usernameHandle = user?.username ?? '';
    final email = user?.email ?? '';
    final bio = user?.bio ?? 'Hey there! I am using Love In Chat.';
    final avatarUrl = user?.profileImageUrl;
    final foregroundUrl = user?.foregroundImageUrl;

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── 1. Header & Hero Section ──────────────────────────────────────
          SliverAppBar(
            pinned: true,
            expandedHeight: 260,
            backgroundColor: Theme.of(context).colorScheme.surface,
            elevation: 0,
            leading: Navigator.canPop(context)
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  )
                : null,
            actions: [
              if (user != null && usernameHandle.isNotEmpty)
                IconButton(
                  tooltip: 'QR Code',
                  icon: const Icon(
                    Icons.qr_code_2_rounded,
                    color: Colors.white,
                  ),
                  onPressed: () => showUserQrSheet(
                    context: context,
                    username: usernameHandle,
                    displayName: displayName,
                    profileImageUrl: avatarUrl,
                  ),
                ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.pin,
              background: Stack(
                fit: StackFit.expand,
                children: [
                  // Cover Image Background
                  GestureDetector(
                    onTap: () => _openImage(foregroundUrl, 'banner'),
                    child: Hero(
                      tag: 'banner',
                      child: _NetworkImage(
                        url: foregroundUrl,
                        fallback: const _BannerPlaceholder(),
                      ),
                    ),
                  ),
                  // Subtle Overlay Gradient
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.2),
                          Colors.transparent,
                          Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
                        ],
                      ),
                    ),
                  ),
                  // Camera Edit Badge for Cover Image
                  if (widget.isOwner)
                    Positioned(
                      right: 16,
                      bottom: 70,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _uploadingForeground ? null : () => _pickAndUpload(foreground: true),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _uploadingForeground
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.camera_alt_outlined, size: 15, color: Colors.white),
                                const SizedBox(width: 6),
                                const Text(
                                  'Cover',
                                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Avatar Overlap
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _ProfileAvatar(
                        url: avatarUrl,
                        username: displayName,
                        isOwner: widget.isOwner,
                        uploading: _uploadingProfile,
                        onView: () => _openImage(avatarUrl, 'avatar'),
                        onEdit: () => _pickAndUpload(foreground: false),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Main Body Content ─────────────────────────────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // User Info Titles
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              displayName,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                letterSpacing: -0.3,
                                height: 1.3,
                              ),
                            ),
                          ),
                          if (user?.isVerified == true)
                            const VerifiedBadge(size: 20),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (usernameHandle.isNotEmpty || email.isNotEmpty)
                        Text(
                          usernameHandle.isNotEmpty ? '@$usernameHandle' : email,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (widget.isOwner && user != null) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              gradient: user.isPremium
                                  ? const LinearGradient(
                                      colors: [
                                        Color(0xFFF59E0B),
                                        Color(0xFFEC4899),
                                      ],
                                    )
                                  : null,
                              color: user.isPremium
                                  ? null
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  user.isPremium
                                      ? Icons.workspace_premium_rounded
                                      : Icons.person_outline_rounded,
                                  size: 15,
                                  color: user.isPremium
                                      ? Colors.white
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  user.isPremium ? 'PREMIUM PLAN' : 'FREE PLAN',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: user.isPremium
                                        ? Colors.white
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),

                      // Bio Card
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Bio',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.grey),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    bio,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.4,
                                      color: Theme.of(context).textTheme.bodyLarge?.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // ── 2. Quick Action Row (For Visitor/Contact) ─────────
                      if (!widget.isOwner && user != null) ...[
                        _QuickActionRow(
                          sending: _sendingMessage,
                          requestSent: _requestSent,
                          isMuted: _isMuted,
                          canStartCalls: ConversationPermissionPolicy.canCallUser(
                            context.watch<ConversationProvider>(),
                            user: user,
                            currentUserId: auth.currentUserId ?? '',
                          ),
                          onMessage: () => _sendMessage(user),
                          onVoiceCall: () => _startCall(user, false),
                          onVideoCall: () => _startCall(user, true),
                          onMuteToggle: () {
                            setState(() => _isMuted = !_isMuted);
                            _toast(_isMuted ? 'Muted notifications' : 'Unmuted notifications');
                          },
                        ),
                        const SizedBox(height: 16),
                      ],

                      // ── 3. Shared Media Preview Card ──────────────────────
                      const _SharedMediaPreviewCard(),
                      const SizedBox(height: 16),

                      // ── 4. Grouped Settings & Security Lists ──────────────
                      if (widget.isOwner)
                        _OwnerSettingsGroupCard(
                          email: email,
                          notificationsEnabled: _notificationsEnabled,
                          onNotificationToggle: (val) {
                            setState(() => _notificationsEnabled = val);
                          },
                          onLogout: _confirmLogout,
                        )
                      else if (user != null)
                        _VisitorSettingsGroupCard(
                          email: email,
                          isBlocked: auth.isUserBlocked(user.id),
                          onBlockToggle: () async {
                            final targetId = user.id;
                            final currentlyBlocked = auth.isUserBlocked(targetId);
                            if (currentlyBlocked) {
                              final ok = await auth.unblockUser(targetId);
                              if (ok) _toast('User unblocked');
                            } else {
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Block User'),
                                  content: Text('Are you sure you want to block ${user.displayName ?? user.username}? You will no longer receive messages or calls from them.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Block'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirm == true) {
                                final ok = await auth.blockUser(targetId);
                                if (ok) _toast('User blocked', error: true);
                              }
                            }
                          },
                        ),
                      const SizedBox(height: 100),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Profile Avatar Component ────────────────────────────────────────────────
class _ProfileAvatar extends StatelessWidget {
  final String? url;
  final String username;
  final bool isOwner;
  final bool uploading;
  final VoidCallback onView;
  final VoidCallback onEdit;

  const _ProfileAvatar({
    required this.url,
    required this.username,
    required this.isOwner,
    required this.uploading,
    required this.onView,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    const double avatarRadius = 52;
    final initial = username.trim().isNotEmpty ? username.trim()[0].toUpperCase() : '?';

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        GestureDetector(
          onTap: onView,
          child: Hero(
            tag: 'avatar',
            child: Container(
              padding: const EdgeInsets.all(3.5),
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
                    width: avatarRadius * 2,
                    height: avatarRadius * 2,
                    child: _NetworkImage(
                      url: url,
                      fallback: Container(
                        color: AppColors.primary.withValues(alpha: 0.15),
                        alignment: Alignment.center,
                        child: Text(
                          initial,
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isOwner)
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: uploading ? null : onEdit,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(context).cardColor, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: uploading
                    ? const Padding(
                        padding: EdgeInsets.all(7),
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.camera_alt_rounded, size: 17, color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }
}

// ── 2. Quick Action Row (4-column pill/rounded buttons) ─────────────────────
class _QuickActionRow extends StatelessWidget {
  final bool sending;
  final bool requestSent;
  final bool isMuted;
  final bool canStartCalls;
  final VoidCallback onMessage;
  final VoidCallback onVoiceCall;
  final VoidCallback onVideoCall;
  final VoidCallback onMuteToggle;

  const _QuickActionRow({
    required this.sending,
    required this.requestSent,
    required this.isMuted,
    this.canStartCalls = true,
    required this.onMessage,
    required this.onVoiceCall,
    required this.onVideoCall,
    required this.onMuteToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            icon: Icons.chat_bubble_rounded,
            label: requestSent ? 'Sent' : 'Message',
            color: AppColors.primary,
            onTap: sending ? null : onMessage,
            loading: sending,
          ),
        ),
        if (canStartCalls) ...[
          const SizedBox(width: 10),
          Expanded(
            child: _ActionButton(
              icon: Icons.call_rounded,
              label: 'Voice',
              color: Colors.green,
              onTap: onVoiceCall,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ActionButton(
              icon: Icons.videocam_rounded,
              label: 'Video',
              color: Colors.blueAccent,
              onTap: onVideoCall,
            ),
          ),
        ],
        const SizedBox(width: 10),
        Expanded(
          child: _ActionButton(
            icon: isMuted ? Icons.notifications_off_rounded : Icons.notifications_active_rounded,
            label: isMuted ? 'Muted' : 'Mute',
            color: Colors.orangeAccent,
            onTap: onMuteToggle,
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool loading;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
    this.loading = false,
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
            border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.25)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              loading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: color),
                    )
                  : Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(
                label,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 3. Shared Media Preview Card Component ──────────────────────────────────
class _SharedMediaPreviewCard extends StatelessWidget {
  const _SharedMediaPreviewCard();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          ListTile(
            title: const Text(
              'Media, Links & Docs',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
            ),
            trailing: const Icon(Icons.chevron_right_rounded, size: 20),
            onTap: () {},
          ),
          SizedBox(
            height: 76,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: 6,
              itemBuilder: (context, index) {
                final icons = [
                  Icons.image_outlined,
                  Icons.play_circle_fill_rounded,
                  Icons.insert_drive_file_outlined,
                  Icons.link_rounded,
                  Icons.mic_rounded,
                  Icons.photo_library_outlined,
                ];
                return Container(
                  width: 72,
                  margin: const EdgeInsets.only(right: 8, bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Icon(
                    icons[index % icons.length],
                    color: AppColors.primary.withValues(alpha: 0.8),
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

// ── 4. Grouped Settings Cards (Owner & Visitor) ─────────────────────────────
class _OwnerSettingsGroupCard extends StatelessWidget {
  final String email;
  final bool notificationsEnabled;
  final ValueChanged<bool> onNotificationToggle;
  final VoidCallback onLogout;

  const _OwnerSettingsGroupCard({
    required this.email,
    required this.notificationsEnabled,
    required this.onNotificationToggle,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardColor;
    final dividerColor = Theme.of(context).dividerColor.withValues(alpha: 0.3);

    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: dividerColor),
          ),
          child: Column(
            children: [
              // E2EE Tile
              const ListTile(
                leading: Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 22),
                title: Text('End-to-End Encryption', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text('Active & Verified Keyring', style: TextStyle(fontSize: 12, color: Colors.green)),
                trailing: Icon(Icons.verified_user_rounded, color: Colors.green, size: 18),
              ),
              Divider(height: 1, indent: 56, color: dividerColor),

              // Notifications Tile with Switch
              SwitchListTile(
                value: notificationsEnabled,
                onChanged: onNotificationToggle,
                activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
                activeThumbColor: AppColors.primary,
                secondary: const Icon(Icons.notifications_none_rounded, color: AppColors.primary, size: 22),
                title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: const Text('Message alerts & ringtone', style: TextStyle(fontSize: 12)),
              ),
              Divider(height: 1, indent: 56, color: dividerColor),

              // Account Details Tile
              ListTile(
                leading: const Icon(Icons.person_outline_rounded, color: AppColors.primary, size: 22),
                title: const Text('Account', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text(email.isNotEmpty ? email : 'Profile details & sign-in info', style: const TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AccountSettingsScreen()),
                ),
              ),
              Divider(height: 1, indent: 56, color: dividerColor),

              // Privacy & Security
              ListTile(
                leading: const Icon(Icons.shield_outlined, color: AppColors.primary, size: 22),
                title: const Text('Privacy & Security', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: const Text('Password, active sessions & security', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PrivacySecurityScreen()),
                ),
              ),
              Divider(height: 1, indent: 56, color: dividerColor),

              // Notification Settings
              ListTile(
                leading: const Icon(Icons.tune_rounded, color: AppColors.primary, size: 22),
                title: const Text('Notification Sounds', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: const Text('Custom ringtones and vibration', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NotificationSettingsScreen()),
                ),
              ),
              Divider(height: 1, indent: 56, color: dividerColor),

              // Switch Account
              ListTile(
                leading: const Icon(Icons.switch_account_outlined, color: AppColors.primary, size: 22),
                title: const Text('Switch Account', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: const Text('Switch between saved profiles', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                onTap: () => showAccountSwitcherSheet(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Destructive Card (Log out)
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.error.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Theme.of(context).colorScheme.error.withValues(alpha: 0.3)),
          ),
          child: ListTile(
            leading: Icon(Icons.logout_rounded, color: Theme.of(context).colorScheme.error, size: 22),
            title: Text(
              'Log out',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.bold,
                fontSize: 14.5,
              ),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.error, size: 20),
            onTap: onLogout,
          ),
        ),
      ],
    );
  }
}

class _VisitorSettingsGroupCard extends StatelessWidget {
  final String email;
  final bool isBlocked;
  final VoidCallback onBlockToggle;

  const _VisitorSettingsGroupCard({
    required this.email,
    required this.isBlocked,
    required this.onBlockToggle,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardColor;
    final dividerColor = Theme.of(context).dividerColor.withValues(alpha: 0.3);

    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: dividerColor),
          ),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 22),
                title: Text('End-to-End Encryption', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text('Messages and calls are encrypted', style: TextStyle(fontSize: 12, color: Colors.green)),
                trailing: Icon(Icons.verified_user_rounded, color: Colors.green, size: 18),
              ),
              if (email.isNotEmpty) ...[
                Divider(height: 1, indent: 56, color: dividerColor),
                ListTile(
                  leading: const Icon(Icons.email_outlined, color: AppColors.primary, size: 22),
                  title: const Text('Email', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                  subtitle: Text(email, style: const TextStyle(fontSize: 12)),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: email));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: const Text('Email copied'),
                          behavior: SnackBarBehavior.floating,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Destructive Card (Block / Unblock User)
        Container(
          decoration: BoxDecoration(
            color: isBlocked
                ? Colors.green.withValues(alpha: 0.08)
                : Theme.of(context).colorScheme.error.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isBlocked
                  ? Colors.green.withValues(alpha: 0.3)
                  : Theme.of(context).colorScheme.error.withValues(alpha: 0.3),
            ),
          ),
          child: ListTile(
            leading: Icon(
              isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
              color: isBlocked ? Colors.green : Theme.of(context).colorScheme.error,
              size: 22,
            ),
            title: Text(
              isBlocked ? 'Unblock User' : 'Block User',
              style: TextStyle(
                color: isBlocked ? Colors.green : Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.bold,
                fontSize: 14.5,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: isBlocked ? Colors.green : Theme.of(context).colorScheme.error,
              size: 20,
            ),
            onTap: onBlockToggle,
          ),
        ),
      ],
    );
  }
}

// ── Image Viewer & Network Image Utilities ──────────────────────────────────
class _NetworkImage extends StatelessWidget {
  final String? url;
  final Widget fallback;

  const _NetworkImage({required this.url, required this.fallback});

  @override
  Widget build(BuildContext context) {
    if (url == null || url!.isEmpty) return fallback;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Stack(
          fit: StackFit.expand,
          children: [
            fallback,
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        );
      },
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}

class _BannerPlaceholder extends StatelessWidget {
  const _BannerPlaceholder();

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.primary.withValues(alpha: 0.35),
              AppColors.secondary.withValues(alpha: 0.15),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
      );
}

class _ImageViewer extends StatelessWidget {
  final String url;
  final String heroTag;
  const _ImageViewer({required this.url, required this.heroTag});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            Center(
              child: Hero(
                tag: heroTag,
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Image.network(url, fit: BoxFit.contain),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  color: Colors.white,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
