import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../model/Response/ConversationResponse.dart';
import '../model/emun/ConversationStatus.dart';
import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../service/ProfileShareService.dart';
import '../util/ShareProfileBottomSheet.dart';
import 'ConversationPage.dart';
import 'UserProfileScreen.dart';

class SharedProfileScreen extends StatefulWidget {
  final String shareToken;
  final SharedProfileData? initialData;
  final VoidCallback? onRequireLogin;
  final VoidCallback? onBackToSignIn;

  const SharedProfileScreen({
    super.key,
    required this.shareToken,
    this.initialData,
    this.onRequireLogin,
    this.onBackToSignIn,
  });

  @override
  State<SharedProfileScreen> createState() => _SharedProfileScreenState();
}

class _SharedProfileScreenState extends State<SharedProfileScreen> {
  SharedProfileData? _profile;
  bool _loading = true;
  bool _notFound = false;
  bool _openingChat = false;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialData;
    _loading = widget.initialData == null;
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final fetched =
        await ProfileShareService.fetchPublicSharedProfile(widget.shareToken);
    if (!mounted) return;
    if (fetched != null) {
      setState(() {
        _profile = fetched;
        _loading = false;
        _notFound = false;
      });
    } else {
      setState(() {
        _loading = false;
        _notFound = _profile == null;
      });
    }
  }

  Future<void> _handleMessageTap(SharedProfileData profile) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) {
      if (widget.onRequireLogin != null) {
        widget.onRequireLogin!.call();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please log in or sign up to send a message.'),
          ),
        );
      }
      return;
    }

    if (profile.userId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open chat for this profile.')),
      );
      return;
    }

    setState(() => _openingChat = true);
    final convos = context.read<ConversationProvider>();
    ConversationResponse? conversation;
    try {
      conversation = await convos.createPrivateConversation(auth, profile.userId);
    } catch (_) {
      conversation = null;
    }
    if (!mounted) return;
    setState(() => _openingChat = false);

    if (conversation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not start conversation.')),
      );
      return;
    }

    if (conversation.status == ConversationStatus.PENDING) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Chat request sent to @${profile.username}.',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConversationPage(
          conversationId: conversation!.id,
          chatName: profile.effectiveName,
          avatar: Icons.person,
          isGroup: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final colors = Theme.of(context).colorScheme;
    final profile = _profile;
    final isOwnProfile = auth.isAuthenticated &&
        profile != null &&
        profile.userId.isNotEmpty &&
        profile.userId == auth.currentUserId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shared Profile'),
        leading: widget.onBackToSignIn != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                tooltip: 'Sign In',
                onPressed: widget.onBackToSignIn,
              )
            : null,
        actions: [
          if (auth.isAuthenticated && profile != null)
            IconButton(
              icon: const Icon(Icons.ios_share_rounded),
              tooltip: 'Share Profile',
              onPressed: () => showShareProfileBottomSheet(
                context,
                userOverride: profile.toPublicUserResponse(),
                shareToken: profile.shareToken,
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_notFound || profile == null)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.link_off_rounded,
                          size: 54,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Profile link unavailable',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'This shared profile link may have expired or does not exist.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        if (widget.onBackToSignIn != null) ...[
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: widget.onBackToSignIn,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.pinkAccent,
                            ),
                            child: const Text('Go to Sign In'),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Card(
                        elevation: 3,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              height: 130,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.pinkAccent.shade100,
                                    Colors.pinkAccent.shade400,
                                  ],
                                ),
                                image: profile.foregroundUrl != null &&
                                        profile.foregroundUrl!.isNotEmpty
                                    ? DecorationImage(
                                        image: NetworkImage(
                                          resolveFileUrl(profile.foregroundUrl!),
                                        ),
                                        fit: BoxFit.cover,
                                      )
                                    : null,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
                              child: Column(
                                children: [
                                  Transform.translate(
                                    offset: const Offset(0, -38),
                                    child: CircleAvatar(
                                      radius: 44,
                                      backgroundColor: colors.surface,
                                      child: CircleAvatar(
                                        radius: 40,
                                        backgroundColor: Colors.pinkAccent
                                            .withValues(alpha: 0.14),
                                        backgroundImage:
                                            profile.avatarUrl != null &&
                                                    profile
                                                        .avatarUrl!.isNotEmpty
                                                ? NetworkImage(
                                                    resolveFileUrl(
                                                      profile.avatarUrl!,
                                                    ),
                                                  )
                                                : null,
                                        child: (profile.avatarUrl == null ||
                                                profile.avatarUrl!.isEmpty)
                                            ? Text(
                                                profile.effectiveName.isNotEmpty
                                                    ? profile.effectiveName[0]
                                                        .toUpperCase()
                                                    : 'U',
                                                style: const TextStyle(
                                                  fontSize: 30,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.pinkAccent,
                                                ),
                                              )
                                            : null,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    profile.effectiveName,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '@${profile.username}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  if (profile.bio != null &&
                                      profile.bio!.trim().isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      profile.bio!.trim(),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 22),
                                  if (!isOwnProfile)
                                    SizedBox(
                                      width: double.infinity,
                                      height: 48,
                                      child: FilledButton.icon(
                                        onPressed: _openingChat
                                            ? null
                                            : () => _handleMessageTap(profile),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: Colors.pinkAccent,
                                        ),
                                        icon: _openingChat
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(
                                                Icons.chat_bubble_rounded,
                                              ),
                                        label: Text(
                                          auth.isAuthenticated
                                              ? 'Message in ChatInLove'
                                              : 'Log In to Message',
                                        ),
                                      ),
                                    ),
                                  if (auth.isAuthenticated &&
                                      !isOwnProfile &&
                                      profile.userId.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 46,
                                      child: OutlinedButton(
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  UserProfileScreen.visitor(
                                                user: profile
                                                    .toPublicUserResponse(),
                                              ),
                                            ),
                                          );
                                        },
                                        child: const Text('View Full Profile'),
                                      ),
                                    ),
                                  ],
                                  if (!auth.isAuthenticated &&
                                      widget.onBackToSignIn != null) ...[
                                    const SizedBox(height: 10),
                                    TextButton(
                                      onPressed: widget.onBackToSignIn,
                                      child: const Text('Back to Sign In'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
    );
  }
}
