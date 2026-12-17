import 'dart:async';
import 'dart:ui';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:provider/provider.dart';
import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/util/responsive_breakpoints.dart';
import 'package:love_in_chat/widget/glassmorphic_navigation_rail.dart';
import 'package:love_in_chat/util/WelcomeBackground.dart';
import 'ConversationPage.dart';
import '../provider/AuthProvider.dart';
import '../provider/ConversationProvider.dart';
import '../service/CallKitService.dart';
import '../service/CallOverlayController.dart';
import '../service/CallRingtoneService.dart';
import '../service/CallSignalingService.dart';
import '../provider/LanguageProvider.dart';
import '../service/CallRegistry.dart';
import '../service/ChatAppearanceService.dart';
import '../service/E2eeService.dart';
import '../service/NotificationService.dart';
import '../service/PresenceService.dart';
import '../service/StompService.dart';
import '../service/pwa_install_detector.dart';
import '../service/web_notification.dart' as web_notif;
import '../util/PwaInstallHelper.dart';
import '../widget/glass_create_group_button.dart';
import '../widget/glassmorphic_bottom_nav_bar.dart';
import 'ChatRequestScreen.dart';
import 'ChatSearchDelegate.dart';
import 'CreateGroupScreen.dart';
import 'IncomingCallScreen.dart';
import 'IncomingGroupCallScreen.dart';
import 'ProfileScreen.dart';
import '../service/notification/CallNotificationAdapter.dart';
import '../service/notification/call_notification_factory.dart';
import 'setting_util/SettingScreen.dart';
import 'home_body/all.dart';

/// Displays a blocking confirmation dialog before sharing private E2EE keys
/// with another signed-in device.
Future<bool> showE2eeKeySyncApprovalDialog(
  BuildContext context,
  KeySyncApprovalRequest request,
) async {
  if (request.isExpired) return false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => AlertDialog(
      title: const Text('Allow encryption key restore?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Another signed-in device is requesting a copy of your encryption keys.',
          ),
          const SizedBox(height: 10),
          Text(
            'Device: ${request.deviceName ?? 'Unknown device'}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            'Device ID: ${request.deviceId}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          const Text(
            'Verification code:',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              request.fingerprint,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Verify this code matches your requesting device before approving. Requests expire after 2 minutes.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(false),
          child: const Text('Deny'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(dialogCtx).pop(!request.isExpired),
          child: const Text('Approve'),
        ),
      ],
    ),
  );
  return result == true && !request.isExpired;
}

class HomeScreen extends StatefulWidget {
  final Function(ThemeMode) onThemeChanged;
  final ThemeMode currentThemeMode;

  const HomeScreen({
    super.key,
    required this.onThemeChanged,
    required this.currentThemeMode,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  double _pageOffset = 0.0;
  bool _notificationsEnabled = true;
  bool _pwaBannerDismissed = false;
  bool _showingKeySyncDialog = false;
  StreamSubscription<RemoteMessage>? _fcmOpenedSub;
  StreamSubscription<web_notif.WebCallNotificationEvent>? _webCallNotifSub;
  AuthProvider? _authProvider;
  ConversationProvider? _conversationProvider;
  CallNotificationAdapter? _callAdapter;

  late final PageController _pageController =
      PageController(initialPage: _selectedIndex);

  String? _selectedDesktopConversationId;
  String? _selectedDesktopChatName;
  IconData? _selectedDesktopAvatar;
  bool _selectedDesktopIsGroup = false;

  void _onSelectDesktopChat(
      String id, String name, IconData avatar, bool isGroup) {
    setState(() {
      _selectedDesktopConversationId = id;
      _selectedDesktopChatName = name;
      _selectedDesktopAvatar = avatar;
      _selectedDesktopIsGroup = isGroup;
    });
  }

  late final List<Widget> _screens = [
    AllChat(onSelectDesktopChat: _onSelectDesktopChat),
    const ChatRequestScreen(),
    const ProfileScreen(),
    SettingScreen(
      onThemeChanged: widget.onThemeChanged,
      currentThemeMode: widget.currentThemeMode,
    ),
  ];

  Map<String, dynamic> _deepNormalizeMap(dynamic raw) {
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(
        k.toString(),
        v is Map ? _deepNormalizeMap(v) : v,
      ));
    }
    return <String, dynamic>{};
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _pageController.addListener(() {
      if (_pageController.hasClients &&
          _pageController.position.hasContentDimensions) {
        final double? page = _pageController.page;
        if (page != null && mounted) {
          final double clamped = page.clamp(0.0, 3.0);
          final int rounded = clamped.round();
          if (_pageOffset != clamped || _selectedIndex != rounded) {
            setState(() {
              _pageOffset = clamped;
              _selectedIndex = rounded;
            });
          }
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authProvider = context.read<AuthProvider>();
      final conversationProvider = context.read<ConversationProvider>();
      _authProvider = authProvider;
      _conversationProvider = conversationProvider;

      conversationProvider.onNewMessageNotification = (message) async {
        if (!_notificationsEnabled) return;
        final excludedSid = message.metadata?.excludeDeviceSessionId?.trim();
        final currentSid = authProvider.currentSessionId?.trim();
        if (excludedSid != null &&
            excludedSid.isNotEmpty &&
            currentSid != null &&
            excludedSid == currentSid) {
          return;
        }
        final chat = conversationProvider.conversations.firstWhere(
          (c) => c.id == message.conversationId,
          orElse: () => ConversationResponse(
            id: message.conversationId,
            type: ConversationType.PRIVATE,
            members: const [],
          ),
        );

        var resolvedMessage = message;
        if (resolvedMessage.isEncrypted &&
            resolvedMessage.decryptedContent == null) {
          resolvedMessage = await E2eeService.instance.decryptMessage(
            authProvider,
            resolvedMessage,
            conversation: chat,
          );
        }

        final myId = authProvider.currentUserId?.trim() ?? '';
        String senderName = resolvedMessage.senderUsername.trim();
        if (senderName.isEmpty) {
          final senderMember = chat.members
              .where((m) => m.userId == resolvedMessage.senderId)
              .firstOrNull;
          senderName = senderMember?.username.trim() ?? '';
        }
        if (senderName.isEmpty && chat.type == ConversationType.PRIVATE) {
          final peer =
              chat.members.where((m) => m.userId != myId).firstOrNull;
          senderName = peer?.username.trim() ?? '';
        }

        final String notifTitle;
        if (chat.type == ConversationType.GROUP &&
            (chat.name?.trim().isNotEmpty ?? false)) {
          notifTitle = senderName.isNotEmpty
              ? '$senderName • ${chat.name!.trim()}'
              : chat.name!.trim();
        } else {
          notifTitle = senderName.isNotEmpty
              ? senderName
              : ((chat.name?.trim().isNotEmpty ?? false)
                    ? chat.name!.trim()
                    : 'New Message');
        }

        await NotificationService.showNotification(
          id: message.conversationId.hashCode,
          title: notifTitle,
          body: resolvedMessage.previewText,
          payload: message.conversationId,
        );
      };

      conversationProvider.initSocket(authProvider);
      if (authProvider.isAuthenticated) {
        final localLang = context.read<LanguageProvider>().languageCode;
        if (authProvider.currentUser?.preferredLanguage != localLang) {
          unawaited(authProvider.syncPreferredLanguage(localLang));
        }
      }
      if (authProvider.accessToken != null) {
        PresenceService().fetchOnlineUsers(authProvider.accessToken!);
      }

      final callAdapter = _callAdapter ??= createAdapter();
      callAdapter.setOnCallDismissed(conversationProvider.markCallEnded);
      callAdapter.initialize(conversationProvider.callSignaling);
      if (kIsWeb) {
        _webCallNotifSub?.cancel();
        _webCallNotifSub =
            web_notif.onWebCallNotificationAction.listen((event) {
          if (!mounted) return;
          final payload = _deepNormalizeMap(event.payload);
          final sid = (payload['callSessionId'] ??
                  payload['callId'] ??
                  payload['conversationId'])
              ?.toString() ??
              '';
          if (event.action == 'decline') {
            unawaited(CallRingtoneService.stop());
            if (sid.isNotEmpty) {
              CallRegistry().markRejected(sid);
              CallKitService.onCallDismissedStream.add(sid);
              unawaited(() async {
                final ok = await CallKitService.postCallAction('reject', sid);
                if (!ok) {
                  conversationProvider.callSignaling.rejectCall(payload);
                }
              }());
            } else {
              conversationProvider.callSignaling.rejectCall(payload);
            }
          } else {
            if (!CallOverlayController.isShowing) {
              conversationProvider.callSignaling.emitIncomingOfferFromPush(
                payload,
                bypassRegistryGate: true,
              );
            }
          }
        });
      }

      if (!kIsWeb) {
        CallKitService.checkActiveCallsOnLaunch(
          conversationProvider.callSignaling,
        );
      }
      callAdapter.requestPermissions().then((_) {
        if (mounted) {
          unawaited(authProvider.syncFcmToken());
          unawaited(authProvider.syncPushTokens());
        }
      });

      if (authProvider.needsUsernameSetup && mounted) {
        _showSetUsernameDialog(authProvider);
      }

      if (!kIsWeb) {
        void handlePushOpen(RemoteMessage message) {
          if (!mounted) return;
          unawaited(conversationProvider.fetchConversations(authProvider));
          final convId =
              (message.data['conversationId'] ?? '').toString().trim();
          if (convId.isNotEmpty &&
              conversationProvider.activeConversationId == convId) {
            unawaited(
              conversationProvider.syncConversationAfterCursor(
                authProvider,
                convId,
              ),
            );
          }
        }

        _fcmOpenedSub?.cancel();
        _fcmOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen(
          handlePushOpen,
        );
        FirebaseMessaging.instance.getInitialMessage().then((message) {
          if (message != null) {
            handlePushOpen(message);
          }
        });
      }

      conversationProvider.onCallBusy = (data) {
        if (!mounted) return;
        final isPermission = data['type']?.toString().toUpperCase() ==
            'CALL_REJECTED_PERMISSION';
        final message = isPermission
            ? callPermissionRejectionMessage(data['reason']?.toString())
            : 'You have an active call or your account is busy on another device.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(message),
          duration: Duration(seconds: isPermission ? 4 : 3),
        ));
      };
      conversationProvider.onActiveCallOnAnotherDevice = () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showMaterialBanner(
          const MaterialBanner(
            content: Text('Active call on another device'),
            leading: Icon(Icons.phone_in_talk_outlined, color: Colors.pinkAccent),
            actions: [SizedBox.shrink()],
          ),
        );
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
        });
      };
      conversationProvider.onCancelRinging = () {
        unawaited(CallRingtoneService.stop());
        if (kIsWeb) {
          web_notif.closeWebNotifications();
        }
        unawaited(CallKitService.endAllCalls());
      };
      conversationProvider.onKeySyncApprovalRequested = (request) async {
        if (!mounted) return false;
        return await _showKeySyncApprovalDialog(request);
      };
      final pendingKeySync = conversationProvider.pendingKeySyncRequest;
      if (pendingKeySync != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final current = conversationProvider.pendingKeySyncRequest;
          if (current == null || current != pendingKeySync) return;
          unawaited(() async {
            final approved = await _showKeySyncApprovalDialog(current);
            if (!mounted) return;
            if (approved && !current.isExpired) {
              await conversationProvider.approvePendingKeySyncRequest(
                authProvider,
                request: current,
              );
            } else {
              conversationProvider.denyPendingKeySyncRequest(request: current);
            }
          }());
        });
      }
      conversationProvider.onCallWaiting = (offer) {
        if (!mounted) return;
        if (!CallOverlayController.isShowing &&
            !conversationProvider.callSignaling.isBusyOrCalling) {
          conversationProvider.onIncomingCall?.call(offer);
          return;
        }

        final previewMap = _deepNormalizeMap(offer);
        final previewFromId =
            (previewMap['fromUserId'] ?? previewMap['callerUserId'])
                    ?.toString() ??
                '';
        String previewCallerName = previewFromId;
        for (final c in conversationProvider.conversations) {
          final m =
              c.members.where((m) => m.userId == previewFromId).firstOrNull;
          if (m != null && m.username.isNotEmpty) {
            previewCallerName = m.username;
            break;
          }
        }
        final previewIsGroup = previewMap['isGroup'] == true ||
            previewMap['type']?.toString() == 'GROUP_CALL_STARTED';
        final previewIsVideo =
            previewMap['callType']?.toString().toUpperCase() == 'VIDEO' ||
                previewMap['isVideo'] == true;
        final kindLabel = previewIsGroup
            ? (previewIsVideo ? 'group video call' : 'group voice call')
            : (previewIsVideo ? 'video call' : 'voice call');

        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) => AlertDialog(
            title: const Text('Call waiting'),
            content: Text(
              previewCallerName.isNotEmpty
                  ? '$previewCallerName is inviting you to a $kindLabel. End your current call to accept?'
                  : 'Another call is ringing. What would you like to do?',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  conversationProvider.callSignaling.rejectCallWaiting(offer);
                  Navigator.of(dialogCtx).pop();
                },
                child: const Text('Decline'),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogCtx).pop();
                  final offerMap = _deepNormalizeMap(offer);
                  final sessionId = offerMap['callSessionId']?.toString() ??
                      offerMap['callId']?.toString() ??
                      offerMap['conversationId']?.toString() ??
                      '';
                  if (sessionId.isNotEmpty) {
                    CallRegistry().markAccepted(sessionId);
                  }

                  if (conversationProvider.callSignaling.isBusyOrCalling) {
                    await conversationProvider.callSignaling.hangup();
                  }
                  if (CallOverlayController.isShowing) {
                    CallOverlayController.closeCall();
                  }

                  final fromId = (offerMap['fromUserId'] ?? offerMap['callerUserId'])?.toString() ?? '';
                  final convId = offerMap['conversationId']?.toString() ?? '';
                  final isGroup = offerMap['isGroup'] == true ||
                      offerMap['type']?.toString() == 'GROUP_CALL_STARTED';
                  final isVideo = offerMap['callType']?.toString().toUpperCase() == 'VIDEO' ||
                      offerMap['isVideo'] == true;
                  final localUserId = context.read<AuthProvider>().currentUserId ?? '';

                  if (isGroup) {
                    final conv = conversationProvider.conversations
                        .where((c) => c.id == convId)
                        .firstOrNull;
                    String callerName = fromId;
                    final callerMember = conv?.members.where((m) => m.userId == fromId).firstOrNull;
                    if (callerMember != null) callerName = callerMember.username;
                    final groupName = conv?.name ?? 'Group Call';

                    CallOverlayController.showGroupCall(
                      context: context,
                      conversationId: convId,
                      groupName: groupName,
                      isVideo: isVideo,
                      localUserId: localUserId,
                      callerUserId: fromId,
                      callerUsername: callerName,
                      callSessionId: (offerMap['callSessionId'] ??
                              offerMap['callId'])
                          ?.toString(),
                    );
                  } else {
                    String callerName = fromId;
                    for (final c in conversationProvider.conversations) {
                      final member = c.members.where((m) => m.userId == fromId).firstOrNull;
                      if (member != null) {
                        callerName = member.username;
                        break;
                      }
                    }
                    offerMap['callerName'] = callerName;
                    offerMap['fromUserId'] = fromId;

                    CallOverlayController.showCall(
                      context: context,
                      remoteUserId: fromId,
                      remoteName: callerName,
                      conversationId: convId,
                      isVideo: isVideo,
                      incomingOffer: offerMap,
                      signalingService: conversationProvider.callSignaling,
                    );
                  }
                },
                child: const Text('End Current & Accept'),
              ),
            ],
          ),
        );
      };
      conversationProvider.onIncomingCall = (rawOffer) {
        if (!mounted) return;

        final regResult = CallRegistry().registerOrMerge(rawOffer);
        if (regResult.entry.isAccepted || regResult.entry.isRejected) {
          debugPrint('[HomeScreen] Call already accepted or rejected in registry. Skipping UI.');
          return;
        }

        final offer = regResult.entry.mergedPayload;
        final fromId = regResult.entry.fromUserId;
        final localUserId = context.read<AuthProvider>().currentUserId ?? '';
        final localUsername =
            context.read<AuthProvider>().currentUser?.username ?? '';

        if (fromId.isEmpty || fromId == localUserId) {
          debugPrint(
              '[HomeScreen] Ignoring self-incoming call offer from $fromId');
          conversationProvider.markCallEnded();
          return;
        }

        final isGroup = regResult.entry.isGroup;
        final convId = regResult.entry.conversationId;
        final callType = offer['callType']?.toString().toUpperCase();

        if (isGroup) {
          final conv = conversationProvider.conversations
              .where((c) => c.id == convId)
              .firstOrNull;

          String callerName = fromId;
          String? callerAvatarUrl;
          final callerMember =
              conv?.members.where((m) => m.userId == fromId).firstOrNull;
          if (callerMember != null) {
            callerName = callerMember.username;
            callerAvatarUrl = callerMember.profileImageUrl;
          }

          final groupName = conv?.name ?? 'Group Call';

          final offerWithDetails = _deepNormalizeMap(offer);
          offerWithDetails['isGroup'] = true;
          offerWithDetails['callerName'] = '$callerName ($groupName)';
          offerWithDetails['groupName'] = groupName;
          offerWithDetails['fromUserId'] = fromId;
          offerWithDetails['callerUserId'] = fromId;
          offerWithDetails['conversationId'] = convId;
          offerWithDetails['callType'] = callType ?? 'AUDIO';
          offerWithDetails['localUserId'] = localUserId;
          offerWithDetails['localUsername'] = localUsername;
          if (callerAvatarUrl != null && callerAvatarUrl.isNotEmpty) {
            offerWithDetails['avatar'] = callerAvatarUrl;
          }

          final appInForeground = WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed &&
              (navigatorKey.currentState?.mounted ?? false);
          if (!appInForeground || kIsWeb) {
            callAdapter.showIncomingCall(offerWithDetails);
          }

          final nav = navigatorKey.currentState;
          if (nav != null &&
              nav.mounted &&
              !IncomingGroupCallScreen.isShowing &&
              !CallOverlayController.isShowing) {
            nav.push(
              MaterialPageRoute(
                builder: (_) => IncomingGroupCallScreen(
                  conversationId: convId,
                  groupName: groupName,
                  isVideo: regResult.entry.isVideo,
                  localUserId: localUserId,
                  callerUserId: fromId,
                  callerUsername: callerName,
                  callerAvatarUrl: callerAvatarUrl,
                  localUsername: localUsername,
                  callSessionId: regResult.entry.callSessionId,
                ),
              ),
            );
          }
        } else {
          String callerName = fromId;
          String? callerAvatarUrl;
          for (final c in conversationProvider.conversations) {
            final member =
                c.members.where((m) => m.userId == fromId).firstOrNull;
            if (member != null) {
              callerName = member.username;
              callerAvatarUrl = member.profileImageUrl;
              break;
            }
          }
          final offerWithDetails = _deepNormalizeMap(offer);
          offerWithDetails['callerName'] = callerName;
          offerWithDetails['fromUserId'] = fromId;
          if (callerAvatarUrl != null && callerAvatarUrl.isNotEmpty) {
            offerWithDetails['avatar'] = callerAvatarUrl;
          }

          final appInForeground = WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed &&
              (navigatorKey.currentState?.mounted ?? false);
          if (!appInForeground || kIsWeb) {
            callAdapter.showIncomingCall(offerWithDetails);
          }

          final nav = navigatorKey.currentState;
          if (nav != null &&
              nav.mounted &&
              !IncomingCallScreen.isShowing &&
              !CallOverlayController.isShowing) {
            nav.push(
              MaterialPageRoute(
                builder: (_) => IncomingCallScreen(
                  offer: offerWithDetails,
                  callerName: callerName,
                  callerAvatarUrl: callerAvatarUrl,
                  signalingService: conversationProvider.callSignaling,
                  cancelStream:
                      conversationProvider.callSignaling.onCancelRinging.stream,
                ),
              ),
            );
          }
        }
      };

      try {
        context.read<ChatRepository>().startListening();
      } catch (_) {}
      conversationProvider.fetchConversations(authProvider);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final auth = _authProvider;
    final convo = _conversationProvider;
    if (auth == null || convo == null) return;

    if (state == AppLifecycleState.resumed) {
      if (auth.isAuthenticated) {
        convo.initSocket(auth);
        unawaited(convo.fetchConversations(auth));
        final activeId = convo.activeConversationId;
        if (activeId != null && activeId.isNotEmpty) {
          unawaited(convo.syncConversationAfterCursor(auth, activeId));
        }
      }
    } else if (state == AppLifecycleState.detached) {
      if (!CallOverlayController.isShowing &&
          !convo.callSignaling.isBusyOrCalling) {
        StompService().disconnect();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _fcmOpenedSub?.cancel();
    _webCallNotifSub?.cancel();
    _conversationProvider?.onKeySyncApprovalRequested = null;
    super.dispose();
  }

  Future<bool> _showKeySyncApprovalDialog(
    KeySyncApprovalRequest request,
  ) async {
    if (!mounted || _showingKeySyncDialog || request.isExpired) return false;
    _showingKeySyncDialog = true;
    try {
      return await showE2eeKeySyncApprovalDialog(context, request);
    } finally {
      _showingKeySyncDialog = false;
    }
  }

  Future<void> _enableWebNotifications() async {
    if (!kIsWeb) return;
    final granted = await NotificationService.requestPermission();
    if (!mounted) return;
    if (granted) {
      final auth = context.read<AuthProvider>();
      unawaited(auth.syncFcmToken());
      unawaited(auth.syncPushTokens());
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(granted
            ? 'Browser notifications enabled.'
            : 'Notifications were not enabled. Allow them in browser settings.'),
      ),
    );
  }

  Future<void> _showSetUsernameDialog(AuthProvider authProvider) async {
    final controller = TextEditingController(
      text: authProvider.currentUser?.username ?? '',
    );
    String? errorText;
    bool saving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.person_outline_rounded, color: Colors.pinkAccent),
              SizedBox(width: 10),
              Text(
                'Set your username',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Choose a username so friends can find and chat with you.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                enabled: !saving,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Username',
                  hintText: 'my_custom_name',
                  errorText: errorText,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () {
                      authProvider.clearNeedsUsernameSetup();
                      Navigator.of(ctx).pop();
                    },
              child: const Text('Skip'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final value = controller.text.trim();
                      if (value.length < 3 || value.length > 30) {
                        setDialogState(() {
                          errorText = 'Use 3 to 30 characters';
                        });
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        errorText = null;
                      });
                      final err = await authProvider.updateUsername(value);
                      if (!ctx.mounted) return;
                      if (err == null) {
                        Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Username updated!')),
                          );
                        }
                      } else {
                        setDialogState(() {
                          saving = false;
                          errorText = err;
                        });
                      }
                    },
              style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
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
    Future<void>.delayed(
      const Duration(milliseconds: 500),
      controller.dispose,
    );
  }

  Future<void> _handleInstallAppTap() async {
    await triggerPwaInstallFlow(
      context,
      onInstalled: () {
        if (mounted) setState(() => _pwaBannerDismissed = true);
      },
    );
  }

  Widget _buildPwaInstallBanner() {
    return PwaInstallBanner(
      onDismiss: () => setState(() => _pwaBannerDismissed = true),
      onInstalled: () {
        if (mounted) setState(() => _pwaBannerDismissed = true);
      },
    );
  }

  void _showNotificationSettings() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.notifications_active, color: Colors.pinkAccent),
              SizedBox(width: 8),
              Text('Notification Mode'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text('Phone Notifications'),
                subtitle:
                const Text('Show alerts when someone sends a message'),
                value: _notificationsEnabled,
                activeTrackColor: Colors.pinkAccent,
                onChanged: (value) {
                  setDialogState(() => _notificationsEnabled = value);
                  setState(() => _notificationsEnabled = value);
                },
              ),
              if (kIsWeb)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _enableWebNotifications,
                    icon: const Icon(Icons.notifications_none),
                    label: const Text('Enable browser notifications'),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close',
                  style: TextStyle(color: Colors.pinkAccent)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBarIcon(BuildContext context) {
    if (_selectedIndex == 2) {
      final user = context.watch<AuthProvider>().currentUser;
      final avatarUrl = user?.profileImageUrl?.trim();
      final hasUrl = avatarUrl != null && avatarUrl.isNotEmpty;
      final name = user?.displayName ?? user?.username ?? '';
      final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

      return Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 4,
            ),
          ],
        ),
        child: CircleAvatar(
          radius: 13,
          backgroundColor: Colors.white.withValues(alpha: 0.25),
          child: hasUrl
              ? ClipOval(
                  child: Image.network(
                    resolveFileUrl(avatarUrl),
                    width: 26,
                    height: 26,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                )
              : Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
        ),
      );
    } else if (_selectedIndex == 3) {
      return const Icon(
        Icons.settings_rounded,
        color: Colors.white,
        size: 26,
      );
    } else {
      return const Icon(
        Icons.favorite_rounded,
        color: Colors.white,
        size: 26,
      );
    }
  }

  Widget _buildDesktopEmptyChatPlaceholder(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    return WelcomeBackground(
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
          margin: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.4),
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PulsingHeartLogo(size: 72),
              const SizedBox(height: 16),
              Text(
                lang.tr('welcome_to_in_love'),
                style: const TextStyle(
                  color: Colors.pinkAccent,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                lang.tr('find_someone_to_chat'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layoutType = ResponsiveBreakpoints.getLayoutType(context);
    final isDesktop = layoutType == DeviceLayoutType.desktop;
    final isTablet = layoutType == DeviceLayoutType.tabletPortrait;
    final isPhone = layoutType == DeviceLayoutType.phone;

    return ValueListenableBuilder<Color>(
      valueListenable: ChatAppearanceService.appBarColor,
      builder: (context, activeAppBarColor, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: ChatAppearanceService.bottomBarColor,
          builder: (context, activeBottomBarColor, _) {
            return ValueListenableBuilder<Color>(
              valueListenable: ChatAppearanceService.iconColor,
              builder: (context, activeIconColor, _) {
                final isDarkAppBar =
                    ThemeData.estimateBrightnessForColor(activeAppBarColor) ==
                        Brightness.dark;
                final appBarFg =
                    isDarkAppBar ? Colors.white : Colors.black87;

                final mainAppBar = AppBar(
                  systemOverlayStyle: kIsWeb
                      ? SystemUiOverlayStyle(
                          statusBarColor: activeAppBarColor,
                          statusBarIconBrightness: isDarkAppBar
                              ? Brightness.light
                              : Brightness.dark,
                          statusBarBrightness: isDarkAppBar
                              ? Brightness.dark
                              : Brightness.light,
                        )
                      : null,
                  backgroundColor: activeAppBarColor.withValues(
                    alpha: isDarkAppBar ? 0.72 : 0.78,
                  ),
                  foregroundColor: appBarFg,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  flexibleSpace: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        color: activeAppBarColor.withValues(
                          alpha: isDarkAppBar ? 0.72 : 0.78,
                        ),
                      ),
                    ),
                  ),
                  shape: Border(
                    bottom: BorderSide(
                      width: 1.2,
                      color: Colors.white.withValues(
                        alpha: isDarkAppBar ? 0.35 : 0.52,
                      ),
                    ),
                  ),
                  title: Row(
                    children: [
                      _buildAppBarIcon(context),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _selectedIndex == 2
                              ? context
                                  .watch<LanguageProvider>()
                                  .tr('my_profile')
                              : _selectedIndex == 3
                                  ? context
                                      .watch<LanguageProvider>()
                                      .tr('nav_settings')
                                  : 'In Love',
                          style: TextStyle(
                            color: appBarFg,
                            fontFamily: 'Montserrat',
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            shadows: isDarkAppBar
                                ? const [
                                    Shadow(
                                      offset: Offset(1.5, 1.5),
                                      blurRadius: 3.0,
                                      color: Color(0x4D000000),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                      if (isPhone && _selectedIndex != 3) ...[
                        IconButton(
                          tooltip: 'Search people',
                          onPressed: () => showSearch(
                            context: context,
                            delegate: ChatSearchDelegate(
                              lang: context.read<LanguageProvider>(),
                            ),
                          ),
                          icon: Icon(Icons.search_rounded, color: appBarFg),
                        ),
                      ],
                        ValueListenableBuilder<bool>(
                          valueListenable:
                              CallOverlayController.minimizedNotifier,
                          builder: (_, minimized, __) {
                            if (!minimized ||
                                !CallOverlayController.isShowing) {
                              return const SizedBox.shrink();
                            }
                            return IconButton(
                              tooltip: 'Back to call',
                              onPressed: CallOverlayController.expandCall,
                              icon: Icon(
                                Icons.phone_in_talk_rounded,
                                color: appBarFg,
                              ),
                            );
                          },
                        ),
                        PopupMenuButton<dynamic>(
                          icon: Icon(Icons.more_vert, color: appBarFg),
                          onSelected: (value) {
                            if (value is ThemeMode) {
                              widget.onThemeChanged(value);
                            } else if (value == 'notification_mode') {
                              _showNotificationSettings();
                            } else if (value == 'install_app') {
                              _handleInstallAppTap();
                            }
                          },
                          itemBuilder: (context) {
                            final lang = context.read<LanguageProvider>();
                            return [
                              PopupMenuItem<ThemeMode>(
                                value: ThemeMode.light,
                                child: Row(children: [
                                  const Icon(Icons.light_mode,
                                      color: Colors.pinkAccent),
                                  const SizedBox(width: 10),
                                  Text(lang.tr('light_theme'))
                                ]),
                              ),
                              PopupMenuItem<ThemeMode>(
                                value: ThemeMode.dark,
                                child: Row(children: [
                                  const Icon(Icons.dark_mode,
                                      color: Colors.pinkAccent),
                                  const SizedBox(width: 10),
                                  Text(lang.tr('dark_theme'))
                                ]),
                              ),
                              PopupMenuItem<ThemeMode>(
                                value: ThemeMode.system,
                                child: Row(children: [
                                  const Icon(Icons.brightness_auto,
                                      color: Colors.pinkAccent),
                                  const SizedBox(width: 10),
                                  Text(lang.tr('system_theme'))
                                ]),
                              ),
                              const PopupMenuDivider(),
                              PopupMenuItem<String>(
                                value: 'notification_mode',
                                child: Row(children: [
                                  const Icon(Icons.notifications,
                                      color: Colors.pinkAccent),
                                  const SizedBox(width: 10),
                                  Text(lang.tr('notification_mode'))
                                ]),
                              ),
                              if (kIsWeb &&
                                  !PwaInstallDetector.detect().isStandalone)
                                PopupMenuItem<String>(
                                  value: 'install_app',
                                  child: Row(children: [
                                    const Icon(Icons.install_mobile,
                                        color: Colors.pinkAccent),
                                    const SizedBox(width: 10),
                                    Text(lang.tr('install_app'))
                                  ]),
                                ),
                            ];
                          },
                        ),
                      ],
                    ),
                  );

                final scaffoldBg = _selectedIndex == 0
                    ? Colors.transparent
                    : Theme.of(context).scaffoldBackgroundColor;

                if (isDesktop || isTablet) {
                  final wideChromeColor = activeAppBarColor.withValues(
                    alpha: isDarkAppBar ? 0.88 : 0.92,
                  );

                  Widget buildWideHeader({required String title}) {
                    return ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(
                          decoration: BoxDecoration(
                            color: wideChromeColor,
                            border: Border(
                              bottom: BorderSide(
                                width: 1.0,
                                color: Colors.white.withValues(
                                  alpha: isDarkAppBar ? 0.16 : 0.45,
                                ),
                              ),
                            ),
                          ),
                          child: SafeArea(
                            bottom: false,
                            child: SizedBox(
                              height: kToolbarHeight,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  children: [
                                    _buildAppBarIcon(context),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: appBarFg,
                                          fontFamily: 'Montserrat',
                                          fontSize: 22,
                                          fontWeight: FontWeight.bold,
                                          shadows: isDarkAppBar
                                              ? const [
                                                  Shadow(
                                                    offset: Offset(1.5, 1.5),
                                                    blurRadius: 3.0,
                                                    color: Color(0x4D000000),
                                                  ),
                                                ]
                                              : null,
                                        ),
                                      ),
                                    ),
                                    ValueListenableBuilder<bool>(
                                      valueListenable: CallOverlayController
                                          .minimizedNotifier,
                                      builder: (_, minimized, __) {
                                        if (!minimized ||
                                            !CallOverlayController.isShowing) {
                                          return const SizedBox.shrink();
                                        }
                                        return IconButton(
                                          tooltip: 'Back to call',
                                          onPressed:
                                              CallOverlayController.expandCall,
                                          icon: Icon(
                                            Icons.phone_in_talk_rounded,
                                            color: appBarFg,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  final wideTitle = _selectedIndex == 2
                      ? context.watch<LanguageProvider>().tr('my_profile')
                      : _selectedIndex == 3
                          ? context
                              .watch<LanguageProvider>()
                              .tr('nav_settings')
                          : 'In Love';

                  if (isDesktop) {
                    final railWidth =
                        ResponsiveBreakpoints.isExpandedRail(context)
                            ? ResponsiveBreakpoints.expandedNavRailWidth
                            : ResponsiveBreakpoints.navRailWidth;

                    return Scaffold(
                      extendBody: true,
                      backgroundColor: scaffoldBg,
                      body: _selectedIndex == 0
                          ? Row(
                              children: [
                                SizedBox(
                                  width: railWidth +
                                      ResponsiveBreakpoints.sidebarWidth,
                                  child: Column(
                                    children: [
                                      buildWideHeader(title: wideTitle),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            GlassmorphicNavigationRail(
                                              selectedIndex: _selectedIndex,
                                              activeBottomBarColor:
                                                  activeBottomBarColor,
                                              onDestinationSelected: (index) {
                                                setState(
                                                  () => _selectedIndex = index,
                                                );
                                              },
                                            ),
                                            Expanded(
                                              child: AllChat(
                                                onSelectDesktopChat:
                                                    _onSelectDesktopChat,
                                                selectedConversationId:
                                                    _selectedDesktopConversationId,
                                                isWideLayout: true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const VerticalDivider(
                                  width: 1,
                                  thickness: 1,
                                  color: Colors.white24,
                                ),
                                Expanded(
                                  child: _selectedDesktopConversationId != null
                                      ? ConversationPage(
                                          key: ValueKey(
                                            _selectedDesktopConversationId,
                                          ),
                                          conversationId:
                                              _selectedDesktopConversationId!,
                                          chatName:
                                              _selectedDesktopChatName ?? '',
                                          avatar: _selectedDesktopAvatar ??
                                              Icons.person,
                                          isGroup: _selectedDesktopIsGroup,
                                        )
                                      : _buildDesktopEmptyChatPlaceholder(
                                          context,
                                        ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                buildWideHeader(title: wideTitle),
                                Expanded(
                                  child: Row(
                                    children: [
                                      GlassmorphicNavigationRail(
                                        selectedIndex: _selectedIndex,
                                        activeBottomBarColor:
                                            activeBottomBarColor,
                                        onDestinationSelected: (index) {
                                          setState(
                                            () => _selectedIndex = index,
                                          );
                                        },
                                      ),
                                      Expanded(
                                        child: _screens[_selectedIndex],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    );
                  }

                  return Scaffold(
                    extendBody: true,
                    backgroundColor: scaffoldBg,
                    body: Column(
                      children: [
                        buildWideHeader(title: wideTitle),
                        Expanded(
                          child: Row(
                            children: [
                              GlassmorphicNavigationRail(
                                selectedIndex: _selectedIndex,
                                activeBottomBarColor: activeBottomBarColor,
                                onDestinationSelected: (index) {
                                  setState(() => _selectedIndex = index);
                                },
                              ),
                              Expanded(
                                child: _selectedIndex == 0
                                    ? const AllChat(isWideLayout: true)
                                    : _screens[_selectedIndex],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Scaffold(
                  extendBody: true,
                  backgroundColor: scaffoldBg,
                  appBar: mainAppBar,
                  body: Column(
                    children: [
                      if (kIsWeb &&
                          !PwaInstallDetector.detect().isStandalone &&
                          !PwaInstallDetector.detect().isIos &&
                          !_pwaBannerDismissed)
                        _buildPwaInstallBanner(),
                      Expanded(
                        child: PageView(
                          controller: _pageController,
                          physics: const BouncingScrollPhysics(),
                          onPageChanged: (index) {
                            if (_selectedIndex != index) {
                              setState(() => _selectedIndex = index);
                            }
                          },
                          children: _screens,
                        ),
                      ),
                    ],
                  ),
                  floatingActionButtonLocation:
                      FloatingActionButtonLocation.endFloat,
                  floatingActionButton: Offstage(
                    offstage: _pageOffset >= 1.0,
                    child: Transform.translate(
                      offset: Offset(
                        -_pageOffset * MediaQuery.sizeOf(context).width,
                        0,
                      ),
                      child: IgnorePointer(
                        ignoring: _selectedIndex != 0,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: GlassCreateGroupButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const CreateGroupScreen(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomNavigationBar: GlassmorphicBottomNavBar(
                    selectedIndex: _selectedIndex,
                    pageOffset: _pageOffset,
                    onDestinationSelected: (index) {
                      if (_selectedIndex != index) {
                        setState(() {
                          _selectedIndex = index;
                          _pageOffset = index.toDouble();
                        });
                        if (_pageController.hasClients) {
                          _pageController.animateToPage(
                            index,
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      }
                    },
                    onScrubFraction: (fraction, viewportWidth) {
                      if (_pageController.hasClients && viewportWidth > 0) {
                        final double maxScroll =
                            _pageController.position.maxScrollExtent;
                        final double targetScroll =
                            (fraction / 3.0) * maxScroll;
                        _pageController.jumpTo(
                          targetScroll.clamp(0.0, maxScroll),
                        );
                        final int rounded = fraction.round().clamp(0, 3);
                        setState(() {
                          _selectedIndex = rounded;
                          _pageOffset = fraction;
                        });
                      }
                    },
                    activeBottomBarColor: activeBottomBarColor,
                    activeIconColor: activeIconColor,
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
