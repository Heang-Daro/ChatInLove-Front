import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/UserResponse.dart';
import 'package:love_in_chat/model/emun/ConversationStatus.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/screen/QrScannerPage.dart';
import 'package:love_in_chat/service/ChatAppearanceService.dart';
import 'package:love_in_chat/service/background/background_style_registry.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/BotBadge.dart';
import 'package:love_in_chat/widget/coc_cloud_search_overlay.dart';
import 'ConversationPage.dart';
import 'UserProfileScreen.dart';

const Duration _debounce = Duration(milliseconds: 350);

/// Material 3 SearchDelegate for searching users by username or display name.
class ChatSearchDelegate extends SearchDelegate<UserResponse?> {
  final Map<String, Future<List<UserResponse>>> _searches = {};

  ChatSearchDelegate({LanguageProvider? lang})
      : super(
          searchFieldLabel: lang?.tr('search_people_by_username') ??
              'Search people by username',
        );

  @override
  ThemeData appBarTheme(BuildContext context) {
    final base = Theme.of(context);

    return base.copyWith(
      scaffoldBackgroundColor: base.colorScheme.surfaceContainerLowest,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        systemOverlayStyle: SystemUiOverlayStyle.light,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Colors.white,
        selectionHandleColor: Colors.white,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(color: Colors.white70, fontSize: 16),
        border: InputBorder.none,
      ),
    );
  }

  @override
  TextStyle? get searchFieldStyle => const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      );

  @override
  List<Widget> buildActions(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    return [
      IconButton(
        tooltip: lang.tr('scan_qr_code'),
        icon: const Icon(Icons.qr_code_scanner_rounded),
        onPressed: () => _openQrScanner(context),
      ),
      if (query.isNotEmpty)
        IconButton(
          tooltip: lang.tr('clear_search'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => query = '',
        ),
    ];
  }

  void _openQrScanner(BuildContext context) async {
    final scannedUsername = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const QrScannerPage(),
      ),
    );

    if (scannedUsername != null && scannedUsername.isNotEmpty) {
      query = scannedUsername;
      if (!context.mounted) return;
      showResults(context);
    }
  }

  @override
  Widget? buildLeading(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    return IconButton(
      tooltip: lang.tr('back'),
      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildResults(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    if (query.trim().isEmpty) {
      return _wrapWithActiveBackground(
        context,
        _SearchState(
          icon: Icons.person_search_rounded,
          title: lang.tr('find_someone_to_chat'),
          message: lang.tr('find_someone_hint'),
        ),
      );
    }
    return _buildResults(context);
  }

  Future<List<UserResponse>> _search(
    ConversationProvider conversations,
    AuthProvider auth,
    String term,
  ) async {
    await Future.delayed(_debounce);
    if (term != query.trim()) {
      _searches.remove(term);
      return const [];
    }
    return conversations.searchUsersFuture(auth, term);
  }

  Widget _wrapWithActiveBackground(BuildContext context, Widget child) {
    return ValueListenableBuilder<String>(
      valueListenable: ChatAppearanceService.homeBackgroundStyle,
      builder: (context, styleId, _) {
        final activeStyle = BackgroundStyleRegistry.findStyle(styleId);

        return ValueListenableBuilder<Color>(
          valueListenable: ChatAppearanceService.backgroundColor,
          builder: (context, customColor, _) {
            return Stack(
              children: [
                Positioned.fill(
                  child: activeStyle.buildBackgroundLayer(
                    context,
                    customColor: customColor,
                  ),
                ),
                Positioned.fill(child: child),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildResults(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final conversations = context.read<ConversationProvider>();
    final lang = context.watch<LanguageProvider>();
    final currentUserId = auth.currentUserId ?? '';
    final term = query.trim();
    final future = _searches.putIfAbsent(
      term,
      () => _search(conversations, auth, term),
    );

    return ValueListenableBuilder<String>(
      valueListenable: ChatAppearanceService.homeBackgroundStyle,
      builder: (context, styleId, _) {
        final activeStyle = BackgroundStyleRegistry.findStyle(styleId);

        return ValueListenableBuilder<Color>(
          valueListenable: ChatAppearanceService.backgroundColor,
          builder: (context, customColor, _) {
            return FutureBuilder<List<UserResponse>>(
              key: ValueKey(term),
              future: future,
              builder: (context, snapshot) {
                final bool isSearching =
                    snapshot.connectionState == ConnectionState.waiting;

                Widget body;

                if (snapshot.hasError) {
                  body = _SearchState(
                    icon: Icons.cloud_off_outlined,
                    title: lang.tr('search_unavailable'),
                    message: lang.tr('check_connection_hint'),
                    retryLabel: lang.tr('try_again'),
                    onRetry: () {
                      _searches.remove(term);
                      showResults(context);
                    },
                  );
                } else {
                  final filtered = (snapshot.data ?? const <UserResponse>[])
                      .where((u) => u.id != currentUserId)
                      .toList();

                  if (filtered.isEmpty && !isSearching) {
                    final noMatchesMsg = lang
                        .tr('nobody_matches_hint')
                        .replaceAll('{term}', term);
                    body = _SearchState(
                      icon: Icons.person_off_outlined,
                      title: lang.tr('no_people_found'),
                      message: noMatchesMsg,
                    );
                  } else {
                    body = ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final user = filtered[index];
                        return _UserSearchCard(
                          key: ValueKey(user.id),
                          user: user,
                          onViewProfile: () => _openProfile(context, user),
                        );
                      },
                    );
                  }
                }

                return Stack(
                  children: [
                    Positioned.fill(
                      child: activeStyle.buildBackgroundLayer(
                        context,
                        customColor: customColor,
                      ),
                    ),
                    Positioned.fill(child: body),
                    Positioned.fill(
                      child: CocCloudSearchOverlay(
                        isSearching: isSearching,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _openProfile(BuildContext context, UserResponse user) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen.visitor(user: user),
      ),
    );
  }
}

// ── Result card: tap anywhere = view profile, button = message ───────────────
class _UserSearchCard extends StatefulWidget {
  final UserResponse user;
  final VoidCallback onViewProfile;

  const _UserSearchCard({
    super.key,
    required this.user,
    required this.onViewProfile,
  });

  @override
  State<_UserSearchCard> createState() => _UserSearchCardState();
}

class _UserSearchCardState extends State<_UserSearchCard> {
  bool _sending = false;
  bool _requested = false;

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(fontWeight: FontWeight.w500, height: 1.35),
          ),
          backgroundColor: error ? Colors.redAccent : AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  Future<void> _message() async {
    if (_sending || _requested) return;
    setState(() => _sending = true);

    final auth = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();

    ConversationResponse? conversation;
    try {
      conversation =
          await convos.createPrivateConversation(auth, widget.user.id);
    } catch (_) {
      conversation = null;
    }

    if (!mounted) return;
    setState(() => _sending = false);

    if (conversation == null) {
      _toast('Could not open this chat. Please try again.', error: true);
      return;
    }

    if (conversation.status == ConversationStatus.PENDING) {
      setState(() => _requested = true);
      _toast(
        'Request sent to ${widget.user.effectiveName}.',
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConversationPage(
          conversationId: conversation!.id,
          chatName: widget.user.effectiveName,
          avatar: Icons.person,
          isGroup: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = context.watch<LanguageProvider>();
    final displayName = user.effectiveName;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.surfaceContainer
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: widget.onViewProfile,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _SearchUserAvatar(
                  name: displayName,
                  url: user.profileImageUrl,
                  radius: 24,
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
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                                height: 1.3,
                              ),
                            ),
                          ),
                          if (user.isVerified) const VerifiedBadge(),
                          if (user.isBot) ...[
                            const SizedBox(width: 4),
                            const BotBadge(),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.username.isNotEmpty
                            ? '@${user.username}'
                            : user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorScheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _requested
                    ? OutlinedButton(
                        onPressed: null,
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          lang.tr('requested'),
                          style: const TextStyle(fontSize: 12, height: 1.35),
                        ),
                      )
                    : FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              AppColors.primary.withValues(alpha: 0.12),
                          foregroundColor: AppColors.primary,
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _sending ? null : _message,
                        icon: _sending
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              )
                            : const Icon(Icons.chat_bubble_outline_rounded,
                                size: 16),
                        label: Text(
                          lang.tr('message_btn'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            height: 1.35,
                          ),
                        ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Avatar Component ────────────────────────────────────────────────────────
class _SearchUserAvatar extends StatelessWidget {
  final String name;
  final String? url;
  final double radius;

  const _SearchUserAvatar({
    required this.name,
    required this.url,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final hasUrl = url != null && url!.trim().isNotEmpty;
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';

    final fallback = Text(
      initial,
      style: const TextStyle(
        color: AppColors.primary,
        fontWeight: FontWeight.bold,
        fontSize: 18,
      ),
    );

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        gradient: AppColors.brandGradient,
        shape: BoxShape.circle,
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: Theme.of(context).cardColor,
        child: hasUrl
            ? ClipOval(
                child: Image.network(
                  resolveFileUrl(url!.trim()),
                  width: radius * 2,
                  height: radius * 2,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => fallback,
                ),
              )
            : fallback,
      ),
    );
  }
}

// ── Empty / error state ──────────────────────────────────────────────────────
class _SearchState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? retryLabel;
  final VoidCallback? onRetry;

  const _SearchState({
    required this.icon,
    required this.title,
    required this.message,
    this.retryLabel,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: isDark
                ? colorScheme.surfaceContainer
                : Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 40, color: AppColors.primary),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(
                    retryLabel ?? 'Try again',
                    style: const TextStyle(height: 1.35),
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
