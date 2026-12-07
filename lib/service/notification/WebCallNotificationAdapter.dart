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
          type == 'CALL_REJECT') {
        unawaited(endAllCalls());
      }
    });
  }

  @override
  Future<void> showIncomingCall(Map<String, dynamic> data) async {
    final result = CallRegistry().registerOrMerge(data);
    if (!result.isNewScreenNeeded) return;

    final entry = result.entry;
    final payload = entry.mergedPayload;
    final callerName = entry.callerName;
    final isVideo = entry.isVideo;
    final isGroup = entry.isGroup;

    final nav = navigatorKey.currentState;
    final context = nav?.context ?? navigatorKey.currentContext;

    // Show browser web notification
    web_notif.showWebNotification(
      isGroup ? 'Incoming Group Call' : 'Incoming Call',
      '$callerName is calling you (${isVideo ? 'Video' : 'Voice'})...',
    );

    await CallRingtoneService.playRingtone();

    if (isGroup) {
      CallOverlayController.showGroupCall(
        context: context,
        conversationId: entry.conversationId,
        groupName: payload['groupName']?.toString() ?? 'Group Call',
        isVideo: isVideo,
        localUserId: payload['localUserId']?.toString() ?? '',
        callerUserId: entry.fromUserId,
        callerUsername: callerName,
        callSessionId: entry.callSessionId,
      );
    } else if (_signalingService != null) {
      CallOverlayController.showCall(
        context: context,
        remoteUserId: entry.fromUserId,
        remoteName: callerName,
        conversationId: entry.conversationId,
        isVideo: isVideo,
        incomingOffer: payload,
        signalingService: _signalingService!,
      );
    }
  }

  @override
  Future<void> endAllCalls() async {
    await CallRingtoneService.stop();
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
