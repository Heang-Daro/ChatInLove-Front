import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:love_in_chat/config/firebase_web_config.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/CallRegistry.dart';
import 'package:love_in_chat/service/CallRingtoneService.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import '../web_notification.dart' as web_notif;
import 'CallNotificationAdapter.dart';

class WebCallNotificationAdapter implements CallNotificationAdapter {
  CallSignalingService? _signalingService;
  VoidCallback? _onCallDismissed;
  StreamSubscription<RemoteMessage>? _fcmSub;
  String? _lastCallTag;

  @visibleForTesting
  set debugSignalingService(CallSignalingService? service) =>
      _signalingService = service;

  @override
  void initialize(CallSignalingService signalingService) {
    _signalingService = signalingService;
    unawaited(web_notif.registerServiceWorker());

    _fcmSub?.cancel();
    _fcmSub = FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
      if (msg.data.isEmpty) return;
      final type = (msg.data['type'] ??
              msg.data['eventType'] ??
              msg.data['notificationType'] ??
              '')
          .toString()
          .toUpperCase()
          .trim();
      if (type == 'INCOMING_CALL' ||
          type == 'CALL_OFFER' ||
          type == 'GROUP_CALL_STARTED') {
        showIncomingCall(msg.data);
      } else if (type == 'CALL_CANCELLED' ||
          type == 'CALL_CANCEL' ||
          type == 'CANCEL_RINGING' ||
          type == 'CALL_ENDED' ||
          type == 'CALL-ENDED' ||
          type == 'CALL_HANGUP' ||
          type == 'CALL_TIMEOUT' ||
          type == 'MISSED_CALL' ||
          type == 'END_CALL' ||
          type == 'CALL_REJECT') {
        final sid = (msg.data['callSessionId'] ?? msg.data['callId'])
                ?.toString()
                .trim() ??
            '';
        final convId = msg.data['conversationId']?.toString().trim() ?? '';
        if (sid.isNotEmpty) {
          CallRegistry().markSessionCancelled(sid, conversationId: convId);
          CallRegistry().remove(sid);
        }
        if (convId.isNotEmpty) {
          CallRegistry().remove(convId);
        }
        _signalingService?.notifyCancelRinging(msg.data);
        unawaited(endAllCalls(tag: sid.isNotEmpty ? sid : convId));
      }
    });
  }

  @override
  Future<void> showIncomingCall(Map<String, dynamic> data) async {
    final result = CallRegistry().registerOrMerge(data);
    final entry = result.entry;
    final payload = entry.mergedPayload;
    final callerName = entry.callerName;
    final isVideo = entry.isVideo;
    final isGroup = entry.isGroup;
    final callTag = entry.callSessionId.isNotEmpty
        ? entry.callSessionId
        : entry.conversationId;
    _lastCallTag = callTag;

    // Show Service Worker notification (renders Accept/Decline action buttons on
    // supported browsers, and brings PWA to IncomingCallScreen on iOS Safari).
    web_notif.showWebCallNotification(
      title: isGroup
          ? (payload['groupName']?.toString() ?? 'Incoming Group Call')
          : callerName,
      body: isGroup
          ? '$callerName started a ${isVideo ? 'video' : 'voice'} call'
          : 'Incoming ${isVideo ? 'video' : 'voice'} call (${isVideo ? 'Video' : 'Voice'})...',
      tag: callTag,
      payload: payload,
    );

    if (!result.isNewScreenNeeded) return;

    await CallRingtoneService.playRingtone();

    // Present IncomingCallScreen / IncomingGroupCallScreen cleanly so the user's
    // Accept tap triggers WebRTC getUserMedia under an active iOS Safari gesture
    // (never auto-mounting CallScreen & auto-answering without a user tap).
    _signalingService?.emitIncomingOfferFromPush(
      payload,
      bypassRegistryGate: true,
    );
  }

  @override
  Future<void> endAllCalls({String? tag}) async {
    final targetTag =
        (tag != null && tag.isNotEmpty) ? tag : (_lastCallTag ?? '');
    web_notif.closeWebNotifications(tag: targetTag.isNotEmpty ? targetTag : null);
    await CallRingtoneService.stop();
    if (!CallKitService.onCallDismissedStream.isClosed) {
      CallKitService.onCallDismissedStream.add(targetTag);
    }
    CallOverlayController.closeCall();
    _onCallDismissed?.call();
  }

  @override
  Future<void> requestPermissions() async {
    await web_notif.requestWebPermission();
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      debugPrint('[WebCallAdapter] FCM permission request error: $e');
    }
  }

  @override
  Future<String?> getPushToken() async {
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return null;
      }
      return await FirebaseMessaging.instance.getToken(
        vapidKey: kFirebaseWebVapidKey,
      );
    } catch (e) {
      debugPrint('[WebCallAdapter] Web Push Token Error: $e');
      return null;
    }
  }

  @override
  void setOnCallDismissed(VoidCallback? callback) {
    _onCallDismissed = callback;
  }
}

CallNotificationAdapter createAdapter() => WebCallNotificationAdapter();
