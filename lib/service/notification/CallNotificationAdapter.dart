import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';

/// Abstract adapter for platform-specific call notifications (CallKit on Mobile, Web Notifications on Web).
abstract class CallNotificationAdapter {
  void initialize(CallSignalingService signalingService);
  Future<void> showIncomingCall(Map<String, dynamic> data);
  Future<void> endAllCalls();
  Future<void> requestPermissions();
  Future<String?> getPushToken();
  void setOnCallDismissed(VoidCallback? callback);
}
