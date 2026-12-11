import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/entities/ios_params.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/config/firebase_web_config.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'CallDeviceIdentity.dart';
import 'CallOverlayController.dart';
import 'CallRegistry.dart';
import 'CallRingtoneService.dart';
import 'CallSignalingService.dart';
import 'NotificationService.dart';
import 'StompService.dart';

/// Global navigator key attached to MaterialApp for top-level navigation from CallKit events
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Top-level background message handler for FCM push notifications
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('[FCM Background] Firebase initialize error: $e');
  }

  debugPrint(
    '[FCM Background] Payload received: notification=${message.notification != null}, data=${message.data}',
  );

  await CallKitService.handleRemoteMessage(message);
}

class CallKitService {
  static final Set<String> _handledCallIds = {};
  static final Set<String> _acceptedSessions = {};
  static CallSignalingService? _signalingService;
  static StreamSubscription? _eventSub;
  static StreamSubscription<RemoteMessage>? _fcmForegroundSub;

  /// Active native CallKit / call session identifier (`null` when no call).
  static final ValueNotifier<String?> activeCallIdNotifier = ValueNotifier(null);
  static String? get activeCallId => activeCallIdNotifier.value;
  static bool get hasActiveCall =>
      (activeCallIdNotifier.value?.isNotEmpty ?? false) ||
      CallOverlayController.isShowing;

  /// Optional callback notified whenever a CallKit incoming call is dismissed,
  /// declined, timed out, or ended so providers can clear in-progress state.
  static VoidCallback? onCallDismissed;

  /// Invoked when the user toggles mute via native CallKit / OS pill UI.
  static ValueChanged<bool?>? onToggleMuteRequested;

  /// Invoked when the user ends an ongoing call from native CallKit / OS UI.
  static VoidCallback? onSystemHangupRequested;

  /// Broadcasts the dismissed/declined session or conversation id so any open
  /// in-app IncomingCallScreen / IncomingGroupCallScreen closes immediately.
  static final StreamController<String> onCallDismissedStream =
      StreamController<String>.broadcast();

  /// True while WE are ending the CallKit UI (after accept/decline), so the
  /// resulting actionCallEnded event doesn't tear down the real call.
  static bool _suppressEnded = false;

  // ── SharedPreferences keys ────────────────────────────────────────────────
  static const _kAccessToken = 'access_token';
  static const _kUserId = 'user_id';
  static const _kUsername = 'username';

  /// Must match the caller's ring timeout (CallScreen._ringTimeout = 45s)
  static const _ringDurationMs = 45000;

  static void setSignalingService(CallSignalingService service) {
    _signalingService = service;
  }

  /// Processes an incoming [RemoteMessage] from a background or terminated
  /// isolate, routing call signals to CallKit and data-only chat messages to
  /// [NotificationService].
  static Future<void> handleRemoteMessage(RemoteMessage message) async {
    final data = message.data;
    final handledAsCall = await handleRemoteMessageData(data);
    if (handledAsCall) return;

    // If Android already displayed a system notification banner from
    // `message.notification`, avoid showing a duplicate local notification.
    if (message.notification != null) return;
    if (data.isEmpty) return;

    final type = _firstNonEmpty([
      data['type'],
      data['eventType'],
      data['notificationType'],
    ]).toUpperCase();

    final looksLikeMessage = type == 'NEW_MESSAGE' ||
        type == 'CHAT_MESSAGE' ||
        type == 'MESSAGE' ||
        type == 'PRIVATE_MESSAGE' ||
        data.containsKey('conversationId') ||
        data.containsKey('messageId') ||
        data.containsKey('content') ||
        data.containsKey('body');
    if (!looksLikeMessage) return;

    final prefs = await SharedPreferences.getInstance();
    final localUserId = prefs.getString(_kUserId) ?? '';
    final senderId = _firstNonEmpty([
      data['senderId'],
      data['fromUserId'],
    ]);
    if (localUserId.isNotEmpty && senderId == localUserId) {
      return;
    }

    final title = _firstNonEmpty([
      data['senderName'],
      data['senderUsername'],
      data['chatName'],
      data['title'],
      data['username'],
      'New Message',
    ]);
    final isEncrypted = _isTrue(data['isEncrypted']);
    final msgType = _firstNonEmpty([
      data['messageType'],
      data['type'],
    ]).toUpperCase();
    final encryptedFallback = msgType == 'IMAGE'
        ? '🔒 New encrypted photo'
        : msgType == 'VIDEO'
            ? '🔒 New encrypted video'
            : '🔒 New encrypted message';
    final rawBody = _firstNonEmpty([
      data['body'],
      data['preview'],
      data['previewText'],
      if (!isEncrypted) data['content'],
      if (!isEncrypted) data['message'],
      isEncrypted ? encryptedFallback : 'Sent you a message',
    ]);
    final body = MessageResponse.stripMarkdownForPreview(rawBody);
    final conversationId = _firstNonEmpty([data['conversationId']]);

    await NotificationService.initializeForBackground();
    await NotificationService.showNotification(
      id: (conversationId.isNotEmpty ? conversationId : title).hashCode,
      title: title,
      body: body.isNotEmpty ? body : rawBody,
      payload: conversationId.isNotEmpty ? conversationId : null,
    );
  }

  /// Processes an incoming FCM data payload for both background and foreground
  /// call events. Returns true if the payload was a call-signaling event.
  static Future<bool> handleRemoteMessageData(Map<String, dynamic> data) async {
    if (data.isEmpty) return false;
    final type = _firstNonEmpty([
      data['type'],
      data['eventType'],
      data['notificationType'],
    ]).toUpperCase();

    if (type == 'INCOMING_CALL' ||
        type == 'CALL_OFFER' ||
        type == 'GROUP_CALL_STARTED') {
      final prefs = await SharedPreferences.getInstance();
      final localUserId = prefs.getString(_kUserId) ?? '';
      final fromId =
          (data['fromUserId'] ?? data['callerUserId'])?.toString() ?? '';
      if (localUserId.isNotEmpty && fromId == localUserId) {
        return true;
      }
      await showIncomingCall(data);
      return true;
    } else if (type == 'CALL_CANCELLED' ||
        type == 'CALL_CANCEL' ||
        type == 'CANCEL_RINGING' ||
        type == 'CALL_HANGUP' ||
        type == 'CALL_REJECT' ||
        type == 'CALL_TIMEOUT' ||
        type == 'MISSED_CALL' ||
        type == 'END_CALL' ||
        type == 'CALL-ENDED' ||
        type == 'CALL_ENDED') {
      final sid = _sessionIdOf(data);
      final convId = data['conversationId']?.toString() ?? '';
      if (sid.isNotEmpty) {
        CallRegistry().markSessionCancelled(sid, conversationId: convId);
        CallRegistry().remove(sid);
      }
      if (convId.isNotEmpty) {
        CallRegistry().remove(convId);
      }
      if (!onCallDismissedStream.isClosed) {
        onCallDismissedStream.add(sid.isNotEmpty ? sid : convId);
        if (convId.isNotEmpty && convId != sid) {
          onCallDismissedStream.add(convId);
        }
      }
      _signalingService?.notifyCancelRinging(data);
      await endAllCalls();
      return true;
    }
    return false;
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Payload & Deep Map Normalization Helpers
  // ───────────────────────────────────────────────────────────────────────────

  static Map<String, dynamic> _deepNormalizeMap(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      return raw.map((k, v) => MapEntry(k, _normalizeValue(v)));
    }
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), _normalizeValue(v)));
    }
    return <String, dynamic>{};
  }

  static dynamic _normalizeValue(dynamic value) {
    if (value is Map) {
      return _deepNormalizeMap(value);
    }
    if (value is List) {
      return value.map(_normalizeValue).toList();
    }
    return value;
  }

  static Map<String, dynamic> _normalizeOfferPayload(dynamic raw) {
    final map = _deepNormalizeMap(raw);
    final rawSdp = map['sdp'];

    if (rawSdp is String && rawSdp.isNotEmpty) {
      if (rawSdp.trim().startsWith('{')) {
        try {
          final decoded = jsonDecode(rawSdp);
          if (decoded is Map) {
            map['sdp'] = _deepNormalizeMap(decoded);
          }
        } catch (_) {}
      } else {
        map['sdp'] = <String, dynamic>{
          'type': map['sdpType']?.toString() ?? 'offer',
          'sdp': rawSdp,
        };
      }
    }
    return map;
  }

  static bool _isTrue(dynamic v) => v == true || v?.toString() == 'true';

  static bool _isVideoCall(Map<String, dynamic> d) =>
      d['callType']?.toString().toUpperCase() == 'VIDEO' || _isTrue(d['isVideo']);

  static bool _isGroupCall(Map<String, dynamic> d) =>
      _isTrue(d['isGroup']) || d['type']?.toString() == 'GROUP_CALL_STARTED';

  static String _sessionIdOf(Map<String, dynamic> d) =>
      d['callSessionId']?.toString() ?? d['callId']?.toString() ?? '';

  static String _callerNameOf(Map<String, dynamic> d, {String fallback = 'Caller'}) =>
      d['callerName']?.toString() ??
          d['fromUsername']?.toString() ??
          d['callerUsername']?.toString() ??
          fallback;

  static String _callerIdOf(Map<String, dynamic> d) =>
      d['fromUserId']?.toString() ?? d['callerUserId']?.toString() ?? '';

  // ───────────────────────────────────────────────────────────────────────────
  // Show / end
  // ───────────────────────────────────────────────────────────────────────────

  static String _firstNonEmpty(List<dynamic> values) {
    for (final v in values) {
      final s = v?.toString().trim() ?? '';
      if (s.isNotEmpty && s != 'null') return s;
    }
    return '';
  }

  static Future<void> showIncomingCall(Map<String, dynamic> data) async {
    if (kIsWeb) return;
    final normalizedData = _normalizeOfferPayload(data);

    final resolvedId = _firstNonEmpty([
      normalizedData['callId'],
      normalizedData['callSessionId'],
      normalizedData['conversationId'],
    ]);
    final callId = resolvedId.isNotEmpty ? resolvedId : const Uuid().v4();

    if (_handledCallIds.contains(callId) || _acceptedSessions.contains(callId)) {
      debugPrint('[CallKit] Call ID $callId already handled/accepted. Skipping.');
      return;
    }

    try {
      final active = await FlutterCallkitIncoming.activeCalls();
      if (active is List && active.any((c) => c['id']?.toString() == callId)) {
        debugPrint('[CallKit] Call ID $callId already active natively. Skipping.');
        _handledCallIds.add(callId);
        return;
      }
    } catch (e) {
      debugPrint('[CallKit] activeCalls check failed: $e');
    }

    _handledCallIds.add(callId);

    final callerName = _callerNameOf(
      normalizedData,
      fallback: normalizedData['fromUserId']?.toString() ?? 'Incoming Call',
    );
    final isVideo = _isVideoCall(normalizedData);
    final isGroup = _isGroupCall(normalizedData);
    final groupName = normalizedData['groupName']?.toString() ??
        normalizedData['chatName']?.toString() ??
        'Group Call';

    final params = CallKitParams(
      id: callId,
      nameCaller: isGroup ? groupName : callerName,
      appName: 'In Love',
      avatar: normalizedData['avatar']?.toString() ?? '',
      handle: isGroup ? '$callerName started a group call' : callerName,
      type: isVideo ? 1 : 0,
      duration: _ringDurationMs,
      textAccept: isGroup ? 'Join' : 'Accept',
      textDecline: 'Decline',
      extra: normalizedData,
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#1A0F16',
        actionColor: '#F50057',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'Incoming Calls',
        missedCallNotificationChannelName: 'Missed Calls',
        isShowFullLockedScreen: true,
        isImportant: true,
      ),
      ios: const IOSParams(
        iconName: 'CallKitIcon',
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        audioSessionActive: true,
        audioSessionPreferredSampleRate: 44100.0,
        audioSessionPreferredIOBufferDuration: 0.005,
        supportsGrouping: false,
        supportsUngrouping: false,
        supportsHolding: false,
        supportsDTMF: true,
      ),
    );

    await FlutterCallkitIncoming.showCallkitIncoming(params);
    _ensureBackgroundEventListener();

    final sessionId = _sessionIdOf(normalizedData);
    if (!isGroup && sessionId.isNotEmpty) {
      unawaited(postCallAction('ringing', sessionId));
    }
  }

  static Future<void> startOutgoingCall({
    required String callId,
    required String callerName,
    required String handle,
    required bool isVideo,
  }) async {
    activeCallIdNotifier.value = callId;
    if (kIsWeb) return;
    if (Platform.isIOS) {
      try {
        final params = CallKitParams(
          id: callId,
          nameCaller: callerName,
          handle: handle,
          type: isVideo ? 1 : 0,
          ios: const IOSParams(
            iconName: 'CallKitIcon',
            handleType: 'generic',
            supportsVideo: true,
            maximumCallGroups: 1,
            maximumCallsPerCallGroup: 1,
            audioSessionActive: true,
            audioSessionPreferredSampleRate: 44100.0,
            audioSessionPreferredIOBufferDuration: 0.005,
            supportsGrouping: false,
            supportsUngrouping: false,
            supportsHolding: false,
            supportsDTMF: true,
          ),
        );
        await FlutterCallkitIncoming.startCall(params);
      } catch (e) {
        debugPrint('[CallKit] startOutgoingCall error: $e');
      }
    }
  }

  static Future<void> markCallConnected(String callId) async {
    if (callId.isNotEmpty) {
      activeCallIdNotifier.value = callId;
    }
    if (kIsWeb || callId.isEmpty) return;
    if (Platform.isIOS) {
      try {
        await FlutterCallkitIncoming.setCallConnected(callId);
      } catch (e) {
        debugPrint('[CallKit] markCallConnected error: $e');
      }
    }
  }

  static Future<void> setSystemMuted(bool muted, {String? callId}) async {
    final targetId = (callId != null && callId.isNotEmpty)
        ? callId
        : activeCallIdNotifier.value;
    if (kIsWeb || targetId == null || targetId.isEmpty) return;
    try {
      await FlutterCallkitIncoming.muteCall(targetId, isMuted: muted);
    } catch (e) {
      debugPrint('[CallKit] setSystemMuted error: $e');
    }
  }

  static Future<void> endAllCalls() async {
    _handledCallIds.clear();
    _acceptedSessions.clear();
    activeCallIdNotifier.value = null;
    await CallRingtoneService.stop();
    onCallDismissed?.call();
    if (!kIsWeb) {
      try {
        await FlutterCallkitIncoming.endAllCalls();
      } catch (_) {}
    }
  }

  /// Dismisses the native CallKit incoming UI without firing [onCallDismissed].
  /// Used when the user accepts from the in-app incoming call screen or
  /// transitions from ringing to the active call on Android.
  static Future<void> dismissIncomingUiSilently({String? keepSessionId}) async {
    if (keepSessionId != null && keepSessionId.isNotEmpty) {
      activeCallIdNotifier.value = keepSessionId;
    }
    if (!kIsWeb && Platform.isIOS && keepSessionId != null && keepSessionId.isNotEmpty) {
      await markCallConnected(keepSessionId);
      return;
    }
    await _endCallKitUiSilently();
  }

  static Future<void> _endCallKitUiSilently() async {
    _suppressEnded = true;
    _handledCallIds.clear();
    try {
      if (!kIsWeb) {
        await FlutterCallkitIncoming.endAllCalls();
      }
    } finally {
      Future.delayed(const Duration(seconds: 3), () => _suppressEnded = false);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Event listeners
  // ───────────────────────────────────────────────────────────────────────────

  /// Ensures native CallKit events (especially Decline/Timeout) are handled even
  /// when the app was killed and woken solely by [firebaseMessagingBackgroundHandler]
  /// without [HomeScreen] mounted yet.
  static void _ensureBackgroundEventListener() {
    if (kIsWeb || _eventSub != null) return;
    _eventSub = FlutterCallkitIncoming.onEvent.listen((CallEvent? event) async {
      if (event == null) return;
      debugPrint('[CallKit BG Event] ${event.event}:${event.body}');

      final body = _deepNormalizeMap(event.body);
      final extra = body['extra'] is Map
          ? _deepNormalizeMap(body['extra'])
          : <String, dynamic>{...body};
      if (_sessionIdOf(extra).isEmpty && body['id'] != null) {
        extra['callSessionId'] = body['id'].toString();
      }

      switch (event.event) {
        case Event.actionCallAccept:
          // Only handle in-isolate accept if Navigator is already mounted;
          // otherwise MainActivity launch + checkActiveCallsOnLaunch handles it.
          if (navigatorKey.currentState != null) {
            await _handleCallAccept(extra);
          }
          break;
        case Event.actionCallDecline:
          await _handleCallDecline(extra);
          break;
        case Event.actionCallTimeout:
          _handledCallIds.clear();
          _acceptedSessions.clear();
          activeCallIdNotifier.value = null;
          await CallRingtoneService.stop();
          onCallDismissed?.call();
          break;
        case Event.actionCallToggleMute:
          final muted = body['isMuted'] is bool ? body['isMuted'] as bool : null;
          onToggleMuteRequested?.call(muted);
          break;
        case Event.actionCallEnded:
          _handledCallIds.clear();
          final endedIdBG = _sessionIdOf(extra);
          if (_suppressEnded ||
              _acceptedSessions.isNotEmpty ||
              activeCallIdNotifier.value != null ||
              (endedIdBG.isNotEmpty && _acceptedSessions.contains(endedIdBG))) {
            debugPrint('[CallKit BG] actionCallEnded suppressed for active/accepted session: $endedIdBG');
            break;
          }
          _acceptedSessions.clear();
          activeCallIdNotifier.value = null;
          await CallRingtoneService.stop();
          onCallDismissed?.call();
          onSystemHangupRequested?.call();
          break;
        default:
          break;
      }
    });
  }

  static void initializeEventListeners(CallSignalingService signalingService) {
    _signalingService = signalingService;

    _fcmForegroundSub?.cancel();
    _fcmForegroundSub = FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
      if (msg.data.isNotEmpty) {
        unawaited(handleRemoteMessageData(msg.data));
      }
    });

    if (kIsWeb) return;

    _eventSub?.cancel();
    _eventSub = FlutterCallkitIncoming.onEvent.listen((CallEvent? event) async {
      if (event == null) return;
      debugPrint('[CallKit Event] ${event.event}:${event.body}');

      final body = _deepNormalizeMap(event.body);
      final extra = body['extra'] is Map
          ? _deepNormalizeMap(body['extra'])
          : <String, dynamic>{...body};
      if (_sessionIdOf(extra).isEmpty && body['id'] != null) {
        extra['callSessionId'] = body['id'].toString();
      }

      switch (event.event) {
        case Event.actionCallAccept:
          await _handleCallAccept(extra);
          break;
        case Event.actionCallDecline:
          await _handleCallDecline(extra);
          break;
        case Event.actionCallTimeout:
          _handledCallIds.clear();
          _acceptedSessions.clear();
          activeCallIdNotifier.value = null;
          await CallRingtoneService.stop();
          onCallDismissed?.call();
          if (!onCallDismissedStream.isClosed) {
            onCallDismissedStream.add(_sessionIdOf(extra));
          }
          break;
        case Event.actionCallToggleMute:
          final muted = body['isMuted'] is bool ? body['isMuted'] as bool : null;
          onToggleMuteRequested?.call(muted);
          break;
        case Event.actionCallEnded:
          _handledCallIds.clear();
          final endedIdFG = _sessionIdOf(extra);
          if (_suppressEnded ||
              _acceptedSessions.isNotEmpty ||
              activeCallIdNotifier.value != null ||
              (endedIdFG.isNotEmpty && _acceptedSessions.contains(endedIdFG))) {
            debugPrint('[CallKit FG] actionCallEnded suppressed for active/accepted session: $endedIdFG');
            break;
          }
          _acceptedSessions.clear();
          activeCallIdNotifier.value = null;
          await CallRingtoneService.stop();
          onCallDismissed?.call();
          onSystemHangupRequested?.call();
          if (!onCallDismissedStream.isClosed) {
            onCallDismissedStream.add(_sessionIdOf(extra));
          }
          break;
        default:
          break;
      }
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Accept / Decline / Takeover REST APIs
  // ───────────────────────────────────────────────────────────────────────────

  static Future<String?> _refreshBackgroundToken(
    SharedPreferences prefs,
  ) async {
    final rt = prefs.getString('refresh_token');
    if (rt == null || rt.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$REST_URL/api/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': rt}),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final nextAccess = decoded['accessToken']?.toString() ?? '';
          final nextRefresh = decoded['refreshToken']?.toString() ?? '';
          if (nextAccess.isNotEmpty) {
            await prefs.setString(_kAccessToken, nextAccess);
            if (nextRefresh.isNotEmpty) {
              await prefs.setString('refresh_token', nextRefresh);
            }
            return nextAccess;
          }
        }
      }
    } catch (e) {
      debugPrint('[CallKit] background token refresh failed: $e');
    }
    return null;
  }

  static Future<bool> postCallAction(String action, String sessionId,
      {Map<String, dynamic>? sdp}) async {
    if (sessionId.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      var token = prefs.getString(_kAccessToken);
      if (token == null || token.isEmpty) return false;

      final bodyData = <String, dynamic>{};
      final deviceId = await CallDeviceIdentity.getOrCreate();
      if (deviceId.isNotEmpty) {
        bodyData['deviceId'] = deviceId;
      }
      if (sdp != null) {
        bodyData['sdp'] = sdp;
      }

      final Uri uri;
      if (action == 'answer-and-end-current') {
        uri = Uri.parse('$REST_URL/api/calls/$sessionId/answer-and-end-current');
      } else if (action == 'join-and-end-current') {
        uri = Uri.parse('$REST_URL/api/groups/calls/$sessionId/join-and-end-current');
      } else {
        uri = Uri.parse('$REST_URL/api/calls/$action/$sessionId');
      }

      Future<http.Response> send(String authToken) => http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $authToken',
              if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
            },
            body: jsonEncode(bodyData),
          )
          .timeout(const Duration(seconds: 5));

      var res = await send(token);
      if (res.statusCode == 401) {
        final refreshed = await _refreshBackgroundToken(prefs);
        if (refreshed != null && refreshed.isNotEmpty) {
          res = await send(refreshed);
        }
      }

      debugPrint('[CallKit] POST $action -> HTTP ${res.statusCode}');
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[CallKit] POST $action error:$e');
      return false;
    }
  }

  static Future<bool> approveTakeover(String requestId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_kAccessToken);
      if (token == null || token.isEmpty) return false;

      final deviceId = await CallDeviceIdentity.getOrCreate();
      final res = await http.post(
        Uri.parse('$REST_URL/api/calls/takeover/$requestId/approve'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
        },
      ).timeout(const Duration(seconds: 5));

      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[CallKit] approveTakeover error: $e');
      return false;
    }
  }

  static Future<bool> denyTakeover(String requestId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_kAccessToken);
      if (token == null || token.isEmpty) return false;

      final deviceId = await CallDeviceIdentity.getOrCreate();
      final res = await http.post(
        Uri.parse('$REST_URL/api/calls/takeover/$requestId/deny'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
          if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
        },
      ).timeout(const Duration(seconds: 5));

      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[CallKit] denyTakeover error: $e');
      return false;
    }
  }

  static Future<NavigatorState?> _waitForNavigator() async {
    for (var i = 0; i < 50; i++) {
      final nav = navigatorKey.currentState;
      if (nav != null) return nav;
      await Future.delayed(const Duration(milliseconds: 100));
    }
    debugPrint('[CallKit] Navigator not ready after 5s.');
    return null;
  }

  static Future<void> _handleCallAccept(Map<String, dynamic> extra) async {
    final normalizedExtra = _normalizeOfferPayload(extra);
    final sessionId = _sessionIdOf(normalizedExtra);

    debugPrint('[CallKit] accept extra keys: ${normalizedExtra.keys.toList()}');

    if (sessionId.isNotEmpty) {
      if (!CallRegistry().markAccepted(sessionId)) {
        debugPrint('[CallKit] Session $sessionId already accepted in registry. Skipping.');
        return;
      }
      if (_acceptedSessions.contains(sessionId)) {
        debugPrint('[CallKit] Session $sessionId already accepted. Skipping.');
        return;
      }
      _acceptedSessions.add(sessionId);
    }

    final conversationId = normalizedExtra['conversationId']?.toString() ?? '';
    final fromUserId = _callerIdOf(normalizedExtra);
    final callerName = _callerNameOf(normalizedExtra);
    final isVideo = _isVideoCall(normalizedExtra);
    final isGroup = _isGroupCall(normalizedExtra);

    await CallRingtoneService.stop();
    if (sessionId.isNotEmpty) {
      activeCallIdNotifier.value = sessionId;
    }
    if (!kIsWeb && Platform.isIOS) {
      await markCallConnected(sessionId);
    } else {
      await _endCallKitUiSilently();
    }

    final prefs = await SharedPreferences.getInstance();
    final localUserId = prefs.getString(_kUserId) ??
        normalizedExtra['localUserId']?.toString() ??
        '';

    final nav = await _waitForNavigator();
    if (nav == null) {
      if (sessionId.isNotEmpty) _acceptedSessions.remove(sessionId);
      onCallDismissed?.call();
      return;
    }

    if (isGroup) {
      final groupName = normalizedExtra['groupName']?.toString() ??
          normalizedExtra['chatName']?.toString() ??
          'Group Call';

      WidgetsBinding.instance.addPostFrameCallback((_) {
        CallOverlayController.showGroupCall(
          conversationId: conversationId,
          groupName: groupName,
          isVideo: isVideo,
          localUserId: localUserId,
          callerUserId: fromUserId,
          callerUsername: callerName,
          callSessionId: sessionId,
        );
      });
      return;
    }

    var signaling = _signalingService;
    if (signaling == null) {
      debugPrint('[CallKit] Signaling service null; creating fallback instance.');
      signaling = CallSignalingService(
        stomp: StompService(),
        localUserId: localUserId,
      );
      _signalingService = signaling;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      CallOverlayController.showCall(
        remoteUserId: fromUserId,
        remoteName: callerName,
        conversationId: conversationId,
        isVideo: isVideo,
        incomingOffer: normalizedExtra,
        signalingService: signaling!,
      );
    });
  }

  static Future<void> _handleCallDecline(Map<String, dynamic> extra) async {
    final normalizedExtra = _normalizeOfferPayload(extra);
    final sessionId = _sessionIdOf(normalizedExtra);
    if (sessionId.isNotEmpty) {
      CallRegistry().markRejected(sessionId);
      _acceptedSessions.remove(sessionId);
    }

    await CallRingtoneService.stop();
    if (sessionId.isNotEmpty) {
      activeCallIdNotifier.value = sessionId;
    }
    if (!kIsWeb && Platform.isIOS) {
      await markCallConnected(sessionId);
    } else {
      await _endCallKitUiSilently();
    }
    onCallDismissed?.call();
    if (!onCallDismissedStream.isClosed) {
      onCallDismissedStream.add(sessionId);
    }

    if (_isGroupCall(normalizedExtra)) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final localUserId = prefs.getString(_kUserId) ??
            normalizedExtra['localUserId']?.toString() ??
            '';
        final localUsername = prefs.getString(_kUsername) ??
            normalizedExtra['localUsername']?.toString() ??
            '';
        final callerId = _callerIdOf(normalizedExtra);
        if (callerId.isNotEmpty) {
          StompService().sendSignal(callerId, {
            'type': 'DECLINE_CALL',
            'fromUserId': localUserId,
            'conversationId': normalizedExtra['conversationId']?.toString() ?? '',
            'isGroup': true,
            'declinedUsername':
            localUsername.isNotEmpty ? localUsername : localUserId,
          });
        }
      } catch (e) {
        debugPrint('[CallKit] group decline signal failed: $e');
      }
      return;
    }

    final ok = await postCallAction('reject', sessionId);
    if ((!ok || (_signalingService?.stomp.isConnected ?? false)) &&
        _signalingService != null) {
      _signalingService!.rejectCall(normalizedExtra);
    }
  }

  static Future<void> checkActiveCallsOnLaunch(
      CallSignalingService signalingService) async {
    _signalingService = signalingService;
    if (kIsWeb) return;

    final dynamic activeCalls = await FlutterCallkitIncoming.activeCalls();
    if (activeCalls is List && activeCalls.isNotEmpty) {
      final call = _deepNormalizeMap(activeCalls.first);
      final extra = call['extra'] is Map
          ? _deepNormalizeMap(call['extra'])
          : <String, dynamic>{};
      final isAccepted = call['isAccepted'] == true || call['accepted'] == true;

      if (isAccepted && extra.isNotEmpty) {
        debugPrint('[CallKit ColdStart] Active accepted call found: $extra');
        await _handleCallAccept(extra);
      }
    }
  }

  static Future<void> requestPermissions() async {
    if (kIsWeb) return;
    try {
      await FlutterCallkitIncoming.requestNotificationPermission({
        "title": "Notification permission",
        "rationaleMessagePermission":
            "Love In Chat needs notification permission to show incoming calls.",
        "postNotificationMessageRequired":
            "Please enable notification permission in Settings for incoming calls.",
      });
      final canFull = await FlutterCallkitIncoming.canUseFullScreenIntent();
      if (canFull != true) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (e) {
      debugPrint('[CallKit Permissions] Request error: $e');
    }
  }

  static Future<String?> getVoipToken() async {
    if (kIsWeb) return null;
    try {
      return await FlutterCallkitIncoming.getDevicePushTokenVoIP();
    } catch (e) {
      debugPrint('[CallKit VoIP Token] Error: $e');
      return null;
    }
  }

  static Future<String?> getFcmToken() async {
    try {
      if (kIsWeb) {
        final settings =
            await FirebaseMessaging.instance.getNotificationSettings();
        if (settings.authorizationStatus != AuthorizationStatus.authorized &&
            settings.authorizationStatus != AuthorizationStatus.provisional) {
          return null;
        }
      }
      return await FirebaseMessaging.instance.getToken(
        vapidKey: kIsWeb ? kFirebaseWebVapidKey : null,
      );
    } catch (e) {
      debugPrint('[FCM Token] Error: $e');
      return null;
    }
  }
}
