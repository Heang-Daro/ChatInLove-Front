import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../screen/CallScreen.dart';
import '../screen/GroupCallScreen.dart';
import 'CallKitService.dart';
import 'CallSignalingService.dart';
import 'SystemPipService.dart';

class CallOverlayController {
  static OverlayEntry? _callEntry;
  static final ValueNotifier<bool> minimizedNotifier = ValueNotifier(false);
  static final ValueNotifier<bool> showingNotifier = ValueNotifier(false);
  static final ValueNotifier<WidgetBuilder?> pipCallBuilderNotifier =
      ValueNotifier(null);
  static final ValueNotifier<int> pipRevisionNotifier = ValueNotifier(0);
  static bool isMinimized = false;
  static bool isShowing = false;
  static String? _activeGroupConversationId;

  static void registerPipCallBuilder(WidgetBuilder? builder) {
    if (pipCallBuilderNotifier.value == builder) return;
    void update() {
      pipCallBuilderNotifier.value = builder;
      notifyPipUpdated();
    }

    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => update());
    } else {
      update();
    }
  }

  static void notifyPipUpdated() {
    void update() {
      pipRevisionNotifier.value = pipRevisionNotifier.value + 1;
    }

    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => update());
    } else {
      update();
    }
  }

  static void clearPipCallBuilder() {
    void update() {
      pipCallBuilderNotifier.value = null;
    }

    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => update());
    } else {
      update();
    }
  }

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
    String? callSessionId,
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
        callSessionId: callSessionId,
      ),
    );

    overlayState.insert(_callEntry!);
  }

  static void closeCall() {
    isShowing = false;
    _activeGroupConversationId = null;
    clearPipCallBuilder();
    showingNotifier.value = false;
    setMinimized(false);
    _callEntry?.remove();
    _callEntry = null;
    unawaited(SystemPipService.endCallPip(exitPip: true));
  }

  static void showTakeoverRequestDialog(Map<String, dynamic> msg) {
    final nav = navigatorKey.currentState;
    final context = nav?.context ?? navigatorKey.currentContext;
    if (context == null) return;

    final requestId =
        msg['requestId']?.toString() ?? msg['id']?.toString() ?? '';
    if (requestId.isEmpty) return;

    final deviceName = msg['deviceName']?.toString() ??
        msg['requestingDeviceId']?.toString() ??
        'ឧបករណ៍ផ្សេងទៀត (Another Device)';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        Timer? autoDenyTimer;
        autoDenyTimer = Timer(const Duration(seconds: 15), () {
          if (Navigator.canPop(ctx)) {
            Navigator.pop(ctx);
            CallKitService.denyTakeover(requestId);
          }
        });

        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('ស្នើសុំផ្ទេរការហៅ (Call Takeover Request)'),
          content: Text(
              '$deviceName កំពុងស្នើសុំបន្តការហៅទូរស័ព្ទនេះ។ តើអ្នកយល់ព្រមផ្ទេរការហៅទៅកាន់ឧបករណ៍នោះទេ?'),
          actions: [
            TextButton(
              onPressed: () {
                autoDenyTimer?.cancel();
                if (Navigator.canPop(ctx)) Navigator.pop(ctx);
                CallKitService.denyTakeover(requestId);
              },
              child: const Text('បដិសេធ (Deny)',
                  style: TextStyle(color: Colors.red)),
            ),
            ElevatedButton(
              onPressed: () async {
                autoDenyTimer?.cancel();
                if (Navigator.canPop(ctx)) Navigator.pop(ctx);
                await CallKitService.approveTakeover(requestId);
              },
              child: const Text('យល់ព្រម (Approve)'),
            ),
          ],
        );
      },
    );
  }
}
