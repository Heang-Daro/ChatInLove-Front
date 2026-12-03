import 'dart:async';

import 'package:flutter/material.dart';
import '../screen/CallScreen.dart';
import '../screen/GroupCallScreen.dart';
import 'CallKitService.dart';
import 'CallSignalingService.dart';
import 'SystemPipService.dart';

class CallOverlayController {
  static OverlayEntry? _callEntry;
  static final ValueNotifier<bool> minimizedNotifier = ValueNotifier(false);
  static final ValueNotifier<bool> showingNotifier = ValueNotifier(false);
  static bool isMinimized = false;
  static bool isShowing = false;
  static String? _activeGroupConversationId;

  static void setMinimized(bool value) {
    isMinimized = value;
    minimizedNotifier.value = value;
  }

  static void expandCall() => setMinimized(false);
  static void minimizeCall() => setMinimized(true);

  static OverlayState? _resolveOverlay(BuildContext? context) {
    return navigatorKey.currentState?.overlay ??
        (context != null ? Overlay.of(context, rootOverlay: true) : null);
  }

  static void showCall({
    BuildContext? context,
    required String remoteUserId,
    required String remoteName,
    required String conversationId,
    required bool isVideo,
    required CallSignalingService signalingService,
    Map<String, dynamic>? incomingOffer,
  }) {
    if (isShowing && _callEntry != null) {
      // If a call is already active, make sure it expands instead of silently ignoring.
      expandCall();
      return;
    }

    final overlayState = _resolveOverlay(context);
    if (overlayState == null) {
      debugPrint('[CallOverlay] OverlayState is null, cannot show call.');
      return;
    }

    isShowing = true;
    _activeGroupConversationId = null;
    showingNotifier.value = true;
    setMinimized(false);

    _callEntry = OverlayEntry(
      builder: (ctx) => CallScreen(
        remoteUserId: remoteUserId,
        remoteName: remoteName,
        conversationId: conversationId,
        isVideo: isVideo,
        signalingService: signalingService,
        incomingOffer: incomingOffer,
      ),
    );

    overlayState.insert(_callEntry!);
  }

  static void showGroupCall({
    BuildContext? context,
    required String conversationId,
    required String groupName,
    required bool isVideo,
    required String localUserId,
    String? callerUserId,
    String? callerUsername,
    List<String> memberUserIds = const [],
  }) {
    if (isShowing && _callEntry != null) {
      if (_activeGroupConversationId == conversationId) {
        expandCall();
        return;
      }
      // Replace stale/previous overlay if switching calls
      closeCall();
    }

    final overlayState = _resolveOverlay(context);
    if (overlayState == null) {
      debugPrint('[CallOverlay] OverlayState is null, cannot show group call.');
      return;
    }

    isShowing = true;
    _activeGroupConversationId = conversationId;
    showingNotifier.value = true;
    setMinimized(false);

    _callEntry = OverlayEntry(
      builder: (ctx) => GroupCallScreen(
        conversationId: conversationId,
        groupName: groupName,
        isVideo: isVideo,
        localUserId: localUserId,
        callerUserId: callerUserId,
        callerUsername: callerUsername,
        memberUserIds: memberUserIds,
      ),
    );

    overlayState.insert(_callEntry!);
  }

  static void closeCall() {
    isShowing = false;
    _activeGroupConversationId = null;
    showingNotifier.value = false;
    setMinimized(false);
    _callEntry?.remove();
    _callEntry = null;
    unawaited(SystemPipService.endCallPip(exitPip: true));
  }
}
