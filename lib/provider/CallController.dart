import 'dart:async';

import 'package:flutter/foundation.dart';
import '../screen/message/GroupCallMessageCard.dart';
import '../service/CallKitService.dart';
import '../service/CallOverlayController.dart';
import '../service/CallRingtoneService.dart';
import '../service/CallSignalingService.dart';
import '../service/IStompService.dart';
import '../service/IceServersProvider.dart';
import '../service/StompService.dart';

class CallController extends ChangeNotifier {
  CallSignalingService? _callSignaling;
  StreamSubscription? _incomingCallSub;
  StreamSubscription? _callWaitingSub;
  StreamSubscription? _callBusySub;
  StreamSubscription? _callSyncSub;
  StreamSubscription? _callCollisionSub;
  StreamSubscription? _cancelRingingSub;
  StreamSubscription? _callEndedSub;
  StreamSubscription? _takeoverRequestSub;

  bool _callInProgress = false;
  bool _activeCallOnAnotherDevice = false;
  int _sessionEpoch = 0;

  final Map<String, ActiveGroupCallInfo> activeGroupCalls = {};

  bool get callInProgress => _callInProgress;
  bool get activeCallOnAnotherDevice => _activeCallOnAnotherDevice;
  int get sessionEpoch => _sessionEpoch;

  void Function(Map<String, dynamic> offer)? onIncomingCall;
  void Function(Map<String, dynamic> offer)? onCallWaiting;
  void Function(Map<String, dynamic> data)? onCallBusy;
  void Function()? onActiveCallOnAnotherDevice;
  void Function()? onCancelRinging;

  CallSignalingService getCallSignaling({
    required IStompService stompService,
    required IceServersProvider iceServersProvider,
    String localUserId = '',
  }) {
    _callSignaling ??= CallSignalingService(
      stomp: stompService is StompService ? stompService : StompService(),
      localUserId: localUserId,
      iceServersProvider: iceServersProvider,
    );
    unawaited(iceServersProvider.warm());
    return _callSignaling!;
  }

  CallSignalingService? get callSignaling => _callSignaling;

  void bindCallListeners({
    required IStompService stompService,
    required IceServersProvider iceServersProvider,
    String? authProviderUserId,
  }) {
    _incomingCallSub?.cancel();
    _callWaitingSub?.cancel();
    _callBusySub?.cancel();
    _callSyncSub?.cancel();
    _callCollisionSub?.cancel();
    _cancelRingingSub?.cancel();
    _callEndedSub?.cancel();
    _takeoverRequestSub?.cancel();

    final signaling = getCallSignaling(
      stompService: stompService,
      iceServersProvider: iceServersProvider,
      localUserId: authProviderUserId ?? '',
    );
    signaling.listenForIncoming();

    _incomingCallSub = signaling.onIncomingCall.stream.listen((offer) {
      final isGroup =
          offer['isGroup'] == true ||
          offer['isGroup']?.toString() == 'true' ||
          offer['type']?.toString().toUpperCase() == 'GROUP_CALL_STARTED';

      if (isGroup) {
        handleGroupCallSignal(offer);
        if (offer['type']?.toString().toUpperCase() == 'GROUP_CALL_STARTED') {
          final callerId = (offer['fromUserId'] ?? offer['callerUserId'])
              ?.toString();
          if (callerId != null && callerId == authProviderUserId) {
            return;
          }
          if (!_callInProgress) {
            _callInProgress = true;
            onIncomingCall?.call(offer);
          }
        }
      } else {
        if (_callInProgress) return;
        _callInProgress = true;
        onIncomingCall?.call(offer);
      }
    });

    _callEndedSub = signaling.onCallEnded.stream.listen((_) {
      markCallEnded();
    });

    _callWaitingSub = signaling.onCallWaiting.stream.listen((offer) {
      onCallWaiting?.call(offer);
    });
    _callBusySub = signaling.onCallBusy.stream.listen((data) {
      onCallBusy?.call(data);
    });
    _callSyncSub = signaling.onCallStateSync.stream.listen((data) {
      if (data['state']?.toString().toUpperCase() == 'ACTIVE') {
        _activeCallOnAnotherDevice = true;
        onActiveCallOnAnotherDevice?.call();
        notifyListeners();
      } else if (data['state']?.toString().toUpperCase() == 'ENDED') {
        _activeCallOnAnotherDevice = false;
        notifyListeners();
      }
    });
    _callCollisionSub = signaling.onCallCollision.stream.listen((offer) {
      onIncomingCall?.call(offer);
    });
    _cancelRingingSub = signaling.onCancelRinging.stream.listen((_) {
      onCancelRinging?.call();
      markCallEnded();
    });
    _takeoverRequestSub = signaling.onTakeoverRequest.stream.listen((msg) {
      CallOverlayController.showTakeoverRequestDialog(msg);
    });
  }

  void handleGroupCallTopicFrame(
    Map<String, dynamic> msg,
    String? currentUserId,
    String? authUserId,
  ) {
    msg['isGroup'] = true;
    handleGroupCallSignal(msg);
    if (msg['type']?.toString() == 'GROUP_CALL_STARTED') {
      final callerId = msg['fromUserId'] ?? msg['callerUserId'];
      if (callerId != null &&
          callerId != currentUserId &&
          callerId != authUserId &&
          !_callInProgress) {
        _callInProgress = true;
        msg['fromUserId'] = callerId;
        onIncomingCall?.call(msg);
      }
    }
  }

  void markCallEnded() {
    _callInProgress = false;
    _activeCallOnAnotherDevice = false;
    notifyListeners();
  }

  // ── Handler Map for GROUP_CALL Signals ─────────────────────────────────────
  late final Map<
    String,
    void Function(Map<String, dynamic> signal, _GroupCallParsedData parsed)
  >
  _groupCallHandlers = {
    'GROUP_CALL_STARTED': _handleGroupCallStarted,
    'CALL_ENDED': _handleGroupCallEnded,
    'CALL-ENDED': _handleGroupCallEnded,
    'CANCEL_RINGING': _handleGroupCallEnded,
    'CALL_CANCEL': _handleGroupCallEnded,
    'CALL_CANCELLED': _handleGroupCallEnded,
    'END_CALL': _handleGroupCallEnded,
    'JOIN_CALL': _handleParticipantChanged,
    'LEAVE_CALL': _handleParticipantChanged,
  };

  void handleGroupCallSignal(Map<String, dynamic> signal) {
    final type = signal['type']?.toString().toUpperCase() ?? '';
    final rawType = signal['type']?.toString() ?? '';
    final sessionId = signal['callSessionId']?.toString().isNotEmpty == true
        ? signal['callSessionId'].toString()
        : signal['conversationId']?.toString() ?? '';
    if (sessionId.isEmpty) return;

    final convId = signal['conversationId']?.toString() ?? '';
    final callerId =
        (signal['fromUserId'] ?? signal['callerUserId'])?.toString() ?? '';
    final rawParticipants = signal['activeParticipants'];
    final int participantCount;
    if (rawParticipants is List) {
      participantCount = rawParticipants.length;
    } else if (rawParticipants is Set) {
      participantCount = rawParticipants.length;
    } else {
      participantCount = 1;
    }
    final callEnded = signal['callEnded'] == true;
    final isVideo = signal['callType']?.toString().toUpperCase() == 'VIDEO' ||
        signal['isVideo'] == true;

    final parsed = _GroupCallParsedData(
      type: rawType,
      upperType: type,
      sessionId: sessionId,
      convId: convId,
      callerId: callerId,
      participantCount: participantCount,
      callEnded: callEnded,
      isVideo: isVideo,
    );

    final handler = _groupCallHandlers[type] ?? _groupCallHandlers[rawType];
    if (handler != null) {
      handler(signal, parsed);
    }
  }

  void _handleGroupCallStarted(
    Map<String, dynamic> signal,
    _GroupCallParsedData p,
  ) {
    activeGroupCalls[p.sessionId] = ActiveGroupCallInfo(
      callSessionId: p.sessionId,
      conversationId: p.convId,
      callerUserId: p.callerId,
      participantCount: p.participantCount,
      isVideo: p.isVideo,
    );
    notifyListeners();
  }

  void _handleGroupCallEnded(
    Map<String, dynamic> signal,
    _GroupCallParsedData p,
  ) {
    if (activeGroupCalls.remove(p.sessionId) != null) {
      notifyListeners();
    } else if (p.convId.isNotEmpty) {
      final keys = activeGroupCalls.entries
          .where((e) => e.value.conversationId == p.convId)
          .map((e) => e.key)
          .toList();
      if (keys.isNotEmpty) {
        for (final k in keys) {
          activeGroupCalls.remove(k);
        }
        notifyListeners();
      }
    }
    _callSignaling?.notifyCancelRinging(signal);
    if (!CallKitService.onCallDismissedStream.isClosed) {
      CallKitService.onCallDismissedStream.add(p.sessionId);
      if (p.convId.isNotEmpty && p.convId != p.sessionId) {
        CallKitService.onCallDismissedStream.add(p.convId);
      }
    }
    unawaited(CallRingtoneService.stop());
    unawaited(CallKitService.endAllCalls());
    markCallEnded();
  }

  void _handleParticipantChanged(
    Map<String, dynamic> signal,
    _GroupCallParsedData p,
  ) {
    if (p.callEnded) {
      activeGroupCalls.remove(p.sessionId);
    } else {
      final existing = activeGroupCalls[p.sessionId];
      if (existing != null) {
        activeGroupCalls[p.sessionId] = ActiveGroupCallInfo(
          callSessionId: p.sessionId,
          conversationId: existing.conversationId,
          callerUserId: existing.callerUserId,
          participantCount: p.participantCount,
          isVideo: p.isVideo || existing.isVideo,
        );
      } else if (p.upperType == 'JOIN_CALL' && p.convId.isNotEmpty) {
        activeGroupCalls[p.sessionId] = ActiveGroupCallInfo(
          callSessionId: p.sessionId,
          conversationId: p.convId,
          callerUserId: p.callerId,
          participantCount: p.participantCount,
          isVideo: p.isVideo,
        );
      }
    }
    notifyListeners();
  }

  void reset() {
    _sessionEpoch++;
    _incomingCallSub?.cancel();
    _callWaitingSub?.cancel();
    _callBusySub?.cancel();
    _callSyncSub?.cancel();
    _callCollisionSub?.cancel();
    _cancelRingingSub?.cancel();
    _callEndedSub?.cancel();
    _takeoverRequestSub?.cancel();
    _incomingCallSub = null;
    _callWaitingSub = null;
    _callBusySub = null;
    _callSyncSub = null;
    _callCollisionSub = null;
    _cancelRingingSub = null;
    _callEndedSub = null;
    _takeoverRequestSub = null;
    _callInProgress = false;
    _activeCallOnAnotherDevice = false;
    activeGroupCalls.clear();
    onIncomingCall = null;
    onCallWaiting = null;
    onCallBusy = null;
    onActiveCallOnAnotherDevice = null;
    onCancelRinging = null;
    _callSignaling?.dispose();
    _callSignaling = null;
    notifyListeners();
  }
}

class _GroupCallParsedData {
  final String type;
  final String upperType;
  final String sessionId;
  final String convId;
  final String callerId;
  final int participantCount;
  final bool callEnded;
  final bool isVideo;

  _GroupCallParsedData({
    required this.type,
    required this.upperType,
    required this.sessionId,
    required this.convId,
    required this.callerId,
    required this.participantCount,
    required this.callEnded,
    required this.isVideo,
  });
}
