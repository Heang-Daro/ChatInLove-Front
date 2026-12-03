import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'CallNotificationAdapter.dart';

class MobileCallNotificationAdapter implements CallNotificationAdapter {
  @override
  void initialize(CallSignalingService signalingService) {
    CallKitService.initializeEventListeners(signalingService);
  }

  @override
  Future<void> showIncomingCall(Map<String, dynamic> data) async {
    await CallKitService.showIncomingCall(data);
  }

  @override
  Future<void> endAllCalls() async {
    await CallKitService.endAllCalls();
  }

  @override
  Future<void> requestPermissions() async {
    await CallKitService.requestPermissions();
  }

  @override
  Future<String?> getPushToken() async {
    return await CallKitService.getFcmToken();
  }

  @override
  void setOnCallDismissed(VoidCallback? callback) {
    CallKitService.onCallDismissed = callback;
  }
}

CallNotificationAdapter createAdapter() => MobileCallNotificationAdapter();
