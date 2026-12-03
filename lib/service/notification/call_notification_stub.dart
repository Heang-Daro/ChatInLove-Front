import 'package:flutter/foundation.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'CallNotificationAdapter.dart';

class StubCallNotificationAdapter implements CallNotificationAdapter {
  @override
  void initialize(CallSignalingService signalingService) {}

  @override
  Future<void> showIncomingCall(Map<String, dynamic> data) async {}

  @override
  Future<void> endAllCalls() async {}

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<String?> getPushToken() async => null;

  @override
  void setOnCallDismissed(VoidCallback? callback) {}
}

CallNotificationAdapter createAdapter() => StubCallNotificationAdapter();
