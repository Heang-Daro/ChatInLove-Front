import 'dart:async' as async;
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:stomp_dart_client/stomp_frame.dart';

import '../model/CallSessionState.dart';
import 'CallDeviceIdentity.dart';
import 'CallKitService.dart';
import 'CallRegistry.dart';
import 'CallRingtoneService.dart';
import 'StompService.dart';
import 'IceServersProvider.dart';

// ── Signal types ──────────────────────────────────────────────────────────────
String callPermissionRejectionMessage(String? reason) {
  switch ((reason ?? '').trim().toUpperCase()) {
    case 'CHAT_REQUEST_NOT_ACCEPTED':
      return 'You cannot call until the chat request is accepted.';
    case 'BOT_CALLS_NOT_ALLOWED':
      return 'This bot does not support voice or video calls.';
    case 'CALL_PERMISSION_DENIED':
    default:
      return 'You do not have permission to start a call in this conversation.';
  }
}

enum SignalType {
  callOffer,
  callAnswer,
  iceCandidate,
  callReject,
  callCancel,
  callHangup,
  callBusy,
}

extension SignalTypeExt on SignalType {
  String get wire {
    switch (this) {
      case SignalType.callOffer:
        return 'CALL_OFFER';
      case SignalType.callAnswer:
        return 'CALL_ANSWER';
      case SignalType.iceCandidate:
        return 'ICE_CANDIDATE';
      case SignalType.callReject:
        return 'CALL_REJECT';
      case SignalType.callCancel:
        return 'CALL_CANCEL';
      case SignalType.callHangup:
        return 'CALL_HANGUP';
      case SignalType.callBusy:
        return 'CALL_BUSY';
    }
  }
}

SignalType? _parseSignalType(String? raw) {
  switch (raw) {
    case 'CALL_OFFER':
      return SignalType.callOffer;
    case 'CALL_ANSWER':
      return SignalType.callAnswer;
    case 'ICE_CANDIDATE':
      return SignalType.iceCandidate;
    case 'CALL_REJECT':
      return SignalType.callReject;
    case 'CALL_CANCEL':
    case 'CALL_CANCELLED':
      return SignalType.callCancel;
    case 'CALL_HANGUP':
    case 'END_CALL':
    case 'END-CALL':
      return SignalType.callHangup;
    case 'CALL_BUSY':
      return SignalType.callBusy;
    default:
      return null;
  }
}

// ── STUN/TURN configuration ───────────────────────────────────────────────────
Future<IceServersConfiguration> _resolveIceServers(
  List<Map<String, String>>? customServers,
  IceServersProvider provider,
) async {
  if (customServers != null && customServers.isNotEmpty) {
    final servers = customServers
        .map((server) => Map<String, dynamic>.from(server))
        .toList();
    return IceServersConfiguration(
      iceServers: servers,
      relayAvailable: IceServersProvider.hasRelayServers(servers),
    );
  }
  return provider.load();
}

const _offerSdpConstraints = {
  'mandatory': {
    'OfferToReceiveAudio': true,
    'OfferToReceiveVideo': true,
  },
  'optional': [],
};

class CallSignalingService {
  final StompService _stomp;
  final String localUserId;
  final List<Map<String, String>>? customIceServers;
  final IceServersProvider iceServersProvider;

  CallSignalingService({
    required StompService stomp,
    required this.localUserId,
    this.customIceServers,
    IceServersProvider? iceServersProvider,
  })  : iceServersProvider = iceServersProvider ?? IceServersProvider(),
        _stomp = stomp;

  StompService get stomp => _stomp;

  // ── State ─────────────────────────────────────────────────────────────────
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  String? _remoteUserId;
  String? _conversationId;
  String? _callSessionId;
  bool _isOffer = false;
  bool _isVideoCall = false;

  CallLifecycleState _lifecycleState = CallLifecycleState.idle;
  CallLifecycleState get lifecycleState => _lifecycleState;
  String? get currentCallSessionId => _callSessionId;

  MediaStream? get latestLocalStream => _localStream;
  MediaStream? get latestRemoteStream => _remoteStream;

  final List<RTCIceCandidate> _pendingCandidates = [];

  // Bounded reconnection timer
  async.Timer? _reconnectTimer;
  async.Timer? _iceRestartDelayTimer;
  static const Duration _maxReconnectDuration = Duration(seconds: 15);

  // Pre-warmed local stream captured synchronously inside user gesture on Web/iOS PWA.
  async.Future<MediaStream?>? _prewarmFuture;
  MediaStream? _prewarmedStream;

  // Tells the server this side is still alive while a call is up (CALL_HEARTBEAT).
  async.Timer? _heartbeatTimer;
  static const Duration _heartbeatInterval = Duration(seconds: 10);

  // True while we are creating a renegotiation offer (ICE restart / enable video).
  bool _makingOffer = false;

  // Resolves when a cold-start call launched from an SDP-less FCM push
  // receives its full CALL_OFFER over STOMP.
  async.Completer<Map<String, dynamic>>? _pendingOfferSdpCompleter;

  // ── Public streams ────────────────────────────────────────────────────────
  final async.StreamController<CallLifecycleState> onLifecycleChanged =
  async.StreamController<CallLifecycleState>.broadcast();

  final async.StreamController<MediaStream> onRemoteStream =
  async.StreamController<MediaStream>.broadcast();

  final async.StreamController<MediaStream> onLocalStream =
  async.StreamController<MediaStream>.broadcast();

  final async.StreamController<Map<String, dynamic>> onIncomingCall =
  async.StreamController<Map<String, dynamic>>.broadcast();

  final async.StreamController<SignalType> onCallEnded =
  async.StreamController<SignalType>.broadcast();

  final async.StreamController<Map<String, dynamic>> onCallBusy =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onCallStateSync =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onCallCollision =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onCancelRinging =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onCallWaiting =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onCallMergedActive =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onTakeoverRequest =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onTakeoverPending =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<Map<String, dynamic>> onTakeoverResult =
  async.StreamController<Map<String, dynamic>>.broadcast();
  final async.StreamController<void> onCalleeRinging =
  async.StreamController<void>.broadcast();
  final async.StreamController<String> onCalleeOffline =
  async.StreamController<String>.broadcast();

  bool _isBusyOrCalling = false;
  bool get isBusyOrCalling => _isBusyOrCalling;

  void _setLifecycleState(CallLifecycleState newState) {
    if (_lifecycleState == newState) return;
    _lifecycleState = newState;
    debugPrint('[CallLifecycle] State changed to: ${newState.name}');
    if (newState == CallLifecycleState.connected) {
      _startHeartbeat();
    } else if (newState == CallLifecycleState.idle ||
        newState == CallLifecycleState.ended) {
      _stopHeartbeat();
    }
    if (!onLifecycleChanged.isClosed) onLifecycleChanged.add(newState);
  }

  void _startHeartbeat() {
    _heartbeatTimer ??= async.Timer.periodic(_heartbeatInterval, (_) {
      final peer = _remoteUserId;
      final sid = _callSessionId;
      if (peer == null || peer.isEmpty || sid == null || sid.isEmpty) return;
      // Caller on an older server still uses the conversationId here: not a real session id.
      if (_isOffer && sid == _conversationId) return;
      _send(peer, {
        'type': 'CALL_HEARTBEAT',
        'fromUserId': localUserId,
        'callSessionId': sid,
        'callId': sid,
      });
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  /// The server creates the real call session; the CALLER used to keep the conversationId as
  /// its "callSessionId" for the whole call, so hang-up / heartbeat referred to a session that
  /// does not exist. Adopt the real id when the server tells us (CALL_SESSION_CREATED, or the
  /// id carried by CALL_ANSWER).
  void _adoptServerSessionId(Map<String, dynamic> msg) {
    final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
    if (sid.isEmpty || !_isOffer || _callSessionId == null) return;
    if (_callSessionId == sid) return;
    // Only for the call we are placing and have not learned the real id of yet.
    if (_callSessionId != _conversationId) return;
    final conv = msg['conversationId']?.toString();
    if (conv != null && conv.isNotEmpty && conv != _conversationId) return;
    debugPrint('[Signaling] Adopted server call session id $sid');
    _callSessionId = sid;
  }

  /// A signal about another call (e.g. a late NO_ANSWER of an older call) must not tear down
  /// the call we are in now.
  bool _isStaleForCurrentCall(String sid) {
    if (sid.isEmpty || _callSessionId == null) return false;
    if (sid == _callSessionId) return false;
    if (_isOffer && _callSessionId == _conversationId) return false; // real id not known yet
    return true;
  }

  /// Tells the peer AND the server that the call is over. Without this, a call that ended
  /// locally (ICE failed, reconnect timeout) stayed ACTIVE on the server and both users kept
  /// being "busy".
  void _sendEndSignalToPeer() {
    final peer = _remoteUserId;
    final sid = _callSessionId;
    if (peer != null && peer.isNotEmpty) {
      _send(peer, {
        'type': (_isOffer && _lifecycleState == CallLifecycleState.outgoingRinging)
            ? SignalType.callCancel.wire
            : SignalType.callHangup.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': sid,
        'callId': sid,
      });
    }
    // Belt and braces: STOMP may be down (that is often why the call dropped).
    if (sid != null && sid.isNotEmpty && sid != _conversationId) {
      async.unawaited(CallKitService.postCallAction('hangup', sid));
    }
  }

  Future<void> _endCallBecauseNetworkFailed() async {
    _sendEndSignalToPeer();
    final sid = _callSessionId;
    if (sid != null) CallRegistry().remove(sid);
    _isBusyOrCalling = false; // was never reset here: the user could not place a new call
    _emitCallEnded(SignalType.callHangup);
    await _teardown();
  }

  void _addDeviceId(Map<String, dynamic> payload) {
    final deviceId = CallDeviceIdentity.cachedId;
    if (deviceId.isNotEmpty) payload['deviceId'] = deviceId;
  }

  bool get hasActivePrivateCall => _pc != null || _localStream != null;

  // ── Public methods ─────────────────────────────────────────────────────────

  void _emitRemoteStream(MediaStream stream) {
    _remoteStream = stream;
    if (!onRemoteStream.isClosed) onRemoteStream.add(stream);
  }

  void _emitLocalStream(MediaStream stream) {
    _localStream = stream;
    if (!onLocalStream.isClosed) onLocalStream.add(stream);
  }

  void _emitIncomingCall(Map<String, dynamic> msg) {
    final result = CallRegistry().registerOrMerge(msg);
    if (result.isNewScreenNeeded) {
      if (!onIncomingCall.isClosed) onIncomingCall.add(result.entry.mergedPayload);
    }
  }

  /// Surfaces a push-delivered incoming offer to the ringing UI (never auto-answering).
  void emitIncomingOfferFromPush(
    Map<String, dynamic> msg, {
    bool bypassRegistryGate = false,
  }) {
    if (bypassRegistryGate) {
      if (!onIncomingCall.isClosed) onIncomingCall.add(msg);
      return;
    }
    _emitIncomingCall(msg);
  }

  /// Begins capturing microphone/camera inside the user's Accept tap gesture
  /// so iOS Safari / WebKit PWA does not reject `getUserMedia` after async
  /// Navigator / STOMP hops.
  void prewarmLocalMediaForAnswer({bool video = false}) {
    if (!kIsWeb) return;
    if (_prewarmFuture != null) return;
    _prewarmFuture = () async {
      try {
        final s = await _getUserMedia(video: video);
        _prewarmedStream = s;
        return s;
      } catch (e) {
        debugPrint('[WebRTC] Prewarm getUserMedia error: $e');
        return null;
      }
    }();
  }

  void _emitCallEnded(SignalType type) {
    _setLifecycleState(CallLifecycleState.ended);
    if (!onCallEnded.isClosed) onCallEnded.add(type);
  }

  void listenForIncoming() {
    async.unawaited(CallDeviceIdentity.getOrCreate());
    _stomp.subscribeToSignaling(_onSignalFrame);
  }

  void notifyCancelRinging(Map<String, dynamic> msg) {
    if (!onCancelRinging.isClosed) {
      onCancelRinging.add(msg);
    }
  }

  void _dismissRingingOverlays(
    Map<String, dynamic> msg, {
    required String sid,
    required String convId,
  }) {
    if (sid.isNotEmpty) {
      CallRegistry().remove(sid);
      CallRegistry().markSessionCancelled(sid, conversationId: convId);
    }
    if (convId.isNotEmpty) {
      CallRegistry().remove(convId);
    }
    notifyCancelRinging(msg);
    if (!CallKitService.onCallDismissedStream.isClosed) {
      if (sid.isNotEmpty) {
        CallKitService.onCallDismissedStream.add(sid);
      } else {
        CallKitService.onCallDismissedStream.add(convId);
      }
      if (convId.isNotEmpty && convId != sid) {
        CallKitService.onCallDismissedStream.add(convId);
      }
    }
  }

  Future<void> _handleRemoteEndOrCancel(
    Map<String, dynamic> msg, {
    required SignalType signalType,
    String reason = '',
  }) async {
    final sid = (msg['callSessionId'] ?? msg['callId'])?.toString().trim() ?? '';
    final convId = msg['conversationId']?.toString().trim() ?? '';

    if (_isStaleForCurrentCall(sid)) {
      debugPrint('[Signaling] Dismissing non-active ringing call $sid ($reason)');
      _dismissRingingOverlays(msg, sid: sid, convId: convId);
      return;
    }

    debugPrint('[Signaling] Call ended/cancelled remotely (${signalType.wire}, reason=$reason, sid=$sid)');
    _dismissRingingOverlays(msg, sid: sid, convId: convId);
    await CallRingtoneService.stop();
    await _teardown();
    _isBusyOrCalling = false;

    final upperReason = reason.toUpperCase();
    if (upperReason == 'OFFLINE' ||
        upperReason == 'USER_OFFLINE' ||
        upperReason == 'UNAVAILABLE') {
      _setLifecycleState(CallLifecycleState.ended);
      if (!onCalleeOffline.isClosed) {
        onCalleeOffline.add('User is offline');
      }
    } else {
      _emitCallEnded(signalType);
    }
    async.unawaited(CallKitService.endAllCalls());
  }

  @visibleForTesting
  Future<void> debugProcessSignal(Map<String, dynamic> msg) =>
      _processSignalMap(msg);

  void _onSignalFrame(StompFrame frame) async {
    if (frame.body == null) return;
    Map<String, dynamic> msg;
    try {
      msg = json.decode(frame.body!) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    await _processSignalMap(msg);
  }

  Future<void> _processSignalMap(Map<String, dynamic> msg) async {

    final type = _parseSignalType(msg['type']?.toString());
    final rawType = msg['type']?.toString().toUpperCase();

    final isGroupSignal = msg['isGroup'] == true ||
        msg['isGroup']?.toString() == 'true';
    if (isGroupSignal && rawType != 'GROUP_CALL_STARTED') {
      // Group WebRTC signaling frames (CALL_OFFER, CALL_ANSWER, ICE_CANDIDATE, LEAVE_CALL, etc.)
      // are handled by GroupCallSignalingService. Ignore them in 1-on-1 CallSignalingService.
      return;
    }

    if (rawType == 'CALL_MERGED_ACTIVE') {
      await CallRingtoneService.stop();
      await CallKitService.endAllCalls();
      _isBusyOrCalling = true;
      if (!onCallMergedActive.isClosed) onCallMergedActive.add(msg);
      return;
    }
    if (rawType == 'CALL_TAKEOVER_REQUEST') {
      if (!onTakeoverRequest.isClosed) onTakeoverRequest.add(msg);
      return;
    }
    if (rawType == 'CALL_TAKEOVER_PENDING') {
      if (!onTakeoverPending.isClosed) onTakeoverPending.add(msg);
      return;
    }
    if (rawType == 'CALL_TAKEOVER_RESULT') {
      final isRequester = msg['isRequester'] == true ||
          (msg['requestingDeviceId']?.toString() == CallDeviceIdentity.cachedId);
      final status = msg['status']?.toString();

      if (isRequester && status == 'denied') {
        _isBusyOrCalling = false;
        await _teardown();
      } else if (!isRequester && status == 'approved') {
        _isBusyOrCalling = false;
        await _teardown();
      }
      if (!onTakeoverResult.isClosed) onTakeoverResult.add(msg);
      return;
    }

    if (rawType == 'CALL_SESSION_CREATED') {
      final dev = msg['deviceId']?.toString() ?? '';
      if (dev.isEmpty || dev == CallDeviceIdentity.cachedId) {
        _adoptServerSessionId(msg);
      }
      if (msg['calleeOnline'] == true ||
          msg['ringing'] == true ||
          msg['calleeRinging'] == true ||
          msg['fcmDelivered'] == true) {
        if (!onCalleeRinging.isClosed) onCalleeRinging.add(null);
      }
      return;
    }
    if (rawType == 'CALL_RINGING' ||
        rawType == 'CALLEE_RINGING' ||
        rawType == 'CALL_DELIVERED' ||
        rawType == 'RINGING') {
      if (!onCalleeRinging.isClosed) onCalleeRinging.add(null);
      return;
    }
    if (rawType == 'USER_OFFLINE' ||
        rawType == 'CALLEE_OFFLINE' ||
        rawType == 'CALL_USER_OFFLINE' ||
        rawType == 'CALL_UNAVAILABLE') {
      final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
      if (_isStaleForCurrentCall(sid)) return;
      await _teardown();
      _isBusyOrCalling = false;
      _setLifecycleState(CallLifecycleState.ended);
      if (!onCalleeOffline.isClosed) {
        onCalleeOffline.add(msg['message']?.toString() ?? 'User is offline');
      }
      return;
    }
    if (rawType == 'CALL_RENEGOTIATE') {
      await _handleRenegotiate(msg);
      return;
    }

    if (rawType == 'CALL_STATE_SYNC') {
      final fromUser = (msg['fromUserId'] ?? msg['callerUserId'])?.toString();
      final otherDevice = msg['deviceId']?.toString();
      if (fromUser == localUserId &&
          otherDevice != null &&
          otherDevice.isNotEmpty &&
          otherDevice != CallDeviceIdentity.cachedId) {
        if (!onCallStateSync.isClosed) onCallStateSync.add(msg);
      }
      return;
    }
    if (rawType == 'CANCEL_RINGING' ||
        rawType == 'CALL_TIMEOUT' ||
        rawType == 'MISSED_CALL') {
      final sid =
          (msg['callSessionId'] ?? msg['callId'])?.toString().trim() ?? '';
      final convId = msg['conversationId']?.toString().trim() ?? '';
      _dismissRingingOverlays(msg, sid: sid, convId: convId);
      await CallRingtoneService.stop();
      async.unawaited(CallKitService.endAllCalls());
      if (!_isOffer && _pc == null && !_isStaleForCurrentCall(sid)) {
        _isBusyOrCalling = false;
        await _teardown();
        _emitCallEnded(SignalType.callCancel);
      }
      return;
    }
    if (rawType == 'COLLISION_AUTO_ACCEPT') {
      final offerUser = (msg['fromUserId'] ?? msg['callerUserId'])?.toString();
      if (_isBusyOrCalling && offerUser != null && offerUser == _remoteUserId) {
        async.unawaited(_autoAcceptCollision(msg));
      } else if (!onCallCollision.isClosed) {
        onCallCollision.add(msg);
      }
      return;
    }
    if (rawType == 'PONG') {
      debugPrint('[Signaling] Received call pulse/pong');
      return;
    }
    if (rawType == 'CALL_STILL_ACTIVE') {
      // Sent by the server to a (re)connecting socket whose account has an ACTIVE call.
      // It also reaches a SECOND device of the same account, so only act when it is OUR call.
      final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
      if (_pc != null && sid.isNotEmpty && sid == _callSessionId &&
          _lifecycleState == CallLifecycleState.reconnecting) {
        await _attemptIceRestart();
      }
      return;
    }
    if (rawType == 'CALL-ENDED' || rawType == 'CALL_ENDED') {
      final reason = msg['reason']?.toString() ?? 'NORMAL';
      await _handleRemoteEndOrCancel(
        msg,
        signalType: SignalType.callHangup,
        reason: reason,
      );
      return;
    }
    if (rawType == 'CALL_ANSWER_REJECTED') {
      // We lost the race (another device answered) or the call is gone. answerCall() has
      // already opened the microphone and a PeerConnection for it: release them.
      final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
      CallRegistry().remove(sid);
      if (sid.isNotEmpty && sid == _callSessionId && !_isOffer) {
        await _teardown();
      }
      _isBusyOrCalling = false;
      _setLifecycleState(CallLifecycleState.ended);
      async.unawaited(CallRingtoneService.stop());
      async.unawaited(CallKitService.endAllCalls());
      if (!onCallBusy.isClosed) onCallBusy.add(msg);
      return;
    }
    if (rawType == 'CALL_REJECTED_BUSY' ||
        rawType == 'ACCOUNT_BUSY_ON_ANOTHER_DEVICE' ||
        rawType == 'CALL_REJECTED_PERMISSION') {
      _isBusyOrCalling = false;
      _setLifecycleState(CallLifecycleState.ended);
      async.unawaited(CallRingtoneService.stop());
      async.unawaited(CallKitService.endAllCalls());
      if (!onCallBusy.isClosed) onCallBusy.add(msg);
      return;
    }

    if (type == null) {
      if (rawType == 'INCOMING_CALL' || rawType == 'CALL_OFFER') {
        if (msg['isCallWaiting'] == true ||
            msg['isCallWaiting']?.toString() == 'true') {
          if (!onCallWaiting.isClosed) onCallWaiting.add(msg);
        } else {
          _emitIncomingCall(msg);
        }
        return;
      }
      if (rawType == 'GROUP_CALL_STARTED') {
        final caller = msg['fromUserId'] ?? msg['callerUserId'];
        if (caller != null && caller != localUserId) {
          msg['isGroup'] = true;
          msg['fromUserId'] = caller;
          _emitIncomingCall(msg);
        }
      }
      return;
    }
    debugPrint('[Signaling] received $type from ${msg['fromUserId']}');

    switch (type) {
      case SignalType.callOffer:
        final fromId = (msg['fromUserId'] ?? msg['callerUserId'])?.toString();
        if (fromId != null && fromId.isNotEmpty && fromId != localUserId) {
          final completer = _pendingOfferSdpCompleter;
          final offerSid =
              (msg['callSessionId'] ?? msg['callId'] ?? msg['conversationId'])
                  ?.toString() ??
              '';
          if (completer != null &&
              !completer.isCompleted &&
              msg['sdp'] != null &&
              (offerSid.isEmpty ||
                  _callSessionId == null ||
                  _callSessionId!.isEmpty ||
                  offerSid == _callSessionId ||
                  offerSid == _conversationId)) {
            completer.complete(msg);
            break;
          }
          if (msg['isCallWaiting'] == true ||
              msg['isCallWaiting']?.toString() == 'true') {
            if (!onCallWaiting.isClosed) onCallWaiting.add(msg);
          } else {
            _emitIncomingCall(msg);
          }
        }
        break;
      case SignalType.callAnswer:
        _handleAnswer(msg);
        break;
      case SignalType.iceCandidate:
        _handleRemoteCandidate(msg);
        break;
      case SignalType.callReject:
      case SignalType.callCancel:
      case SignalType.callHangup:
      case SignalType.callBusy:
        await _handleRemoteEndOrCancel(
          msg,
          signalType: type,
          reason: msg['reason']?.toString() ?? rawType ?? '',
        );
        break;
    }
  }

  // ── Outbound signaling helpers ────────────────────────────────────────────

  void _send(String targetUserId, Map<String, dynamic> payload) {
    _addDeviceId(payload);
    _stomp.sendSignal(targetUserId, payload);
  }

  void respondToTakeover({
    required String requestId,
    required bool approved,
  }) {
    _send(localUserId, {
      'type': 'CALL_TAKEOVER_RESPONSE',
      'requestId': requestId,
      'approved': approved,
    });
  }

  void sendPing(String targetUserId) {
    _send(targetUserId, {'type': 'ping'});
  }

  void sendEndCall(String targetUserId, String sessionId) {
    _send(targetUserId, {
      'type': 'end-call',
      'callId': sessionId,
      'callSessionId': sessionId,
    });
  }

  // ── Start a call (caller side) ────────────────────────────────────────────

  Future<void> startCall({
    required String remoteUserId,
    required String conversationId,
    bool video = false,
  }) async {
    if (_isBusyOrCalling) {
      if (!onCallBusy.isClosed) {
        onCallBusy.add(const {'type': 'CALL_REJECTED_BUSY'});
      }
      return;
    }
    _isBusyOrCalling = true;
    await CallDeviceIdentity.getOrCreate();
    await _teardown();

    _remoteUserId = remoteUserId;
    _conversationId = conversationId;
    _callSessionId = conversationId;
    _isOffer = true;
    _isVideoCall = video;
    _setLifecycleState(CallLifecycleState.outgoingRinging);

    final stream = await _getUserMedia(video: video);
    _emitLocalStream(stream);

    await _createPeerConnection();

    final stateSync = <String, dynamic>{
      'type': 'CALL_STATE_SYNC',
      'state': 'ACTIVE',
      'callType': video ? 'VIDEO' : 'AUDIO',
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'fromUserId': localUserId,
    };
    _addDeviceId(stateSync);
    _send(localUserId, stateSync);

    _localStream!.getTracks().forEach((t) => _pc!.addTrack(t, _localStream!));

    final offer = await _pc!.createOffer(_offerSdpConstraints);
    await _pc!.setLocalDescription(offer);

    _send(remoteUserId, {
      'type': SignalType.callOffer.wire,
      'fromUserId': localUserId,
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'callType': video ? 'VIDEO' : 'AUDIO',
      'sdp': offer.toMap(),
    });
  }

  Future<void> _autoAcceptCollision(Map<String, dynamic> offerMsg) async {
    await answerCall(
      offerMsg: offerMsg,
      video: offerMsg['callType']?.toString().toUpperCase() == 'VIDEO',
    );
  }

  // ── Answer an incoming call (callee side) ─────────────────────────────────

  Future<void> answerCall({
    required Map<String, dynamic> offerMsg,
    bool video = false,
  }) async {
    final sessionId = offerMsg['callSessionId']?.toString() ??
        offerMsg['callId']?.toString() ??
        offerMsg['conversationId']?.toString() ??
        '';

    // Idempotency guard: if already connecting or connected for this sessionId, skip
    if (_callSessionId == sessionId &&
        (_lifecycleState == CallLifecycleState.connecting ||
            _lifecycleState == CallLifecycleState.connected)) {
      debugPrint('[Signaling] answerCall already in progress for session $sessionId');
      return;
    }

    final pendingPrewarmFuture = _prewarmFuture;
    final cachedPrewarmStream = _prewarmedStream;
    _prewarmFuture = null;
    _prewarmedStream = null;

    final savedCandidates = List<RTCIceCandidate>.from(_pendingCandidates);
    await _teardown();
    _pendingCandidates.addAll(savedCandidates);

    _callSessionId = sessionId;
    _remoteUserId = offerMsg['fromUserId']?.toString();
    _conversationId = offerMsg['conversationId']?.toString();
    _isOffer = false;
    _isBusyOrCalling = true;
    _isVideoCall = video;
    _setLifecycleState(CallLifecycleState.connecting);

    final MediaStream stream = cachedPrewarmStream ??
        (pendingPrewarmFuture != null ? await pendingPrewarmFuture : null) ??
        await _getUserMedia(video: video);
    _emitLocalStream(stream);

    await _createPeerConnection();
    _localStream!.getTracks().forEach((t) => _pc!.addTrack(t, _localStream!));

    Map<String, dynamic>? sdpMap = _extractSdpMap(offerMsg);
    if (sdpMap == null || sdpMap['sdp'] == null) {
      final regEntry = CallRegistry().get(sessionId);
      if (regEntry != null) {
        sdpMap = _extractSdpMap(regEntry.mergedPayload);
      }
    }

    if (sdpMap == null || sdpMap['sdp'] == null) {
      // Cold-start FCM notifications omit SDP due to the 4KB FCM payload cap;
      // wait briefly for the full CALL_OFFER frame over STOMP.
      final completer = async.Completer<Map<String, dynamic>>();
      _pendingOfferSdpCompleter = completer;
      try {
        final arrived = await completer.future
            .timeout(const Duration(seconds: 10));
        sdpMap = _extractSdpMap(arrived);
      } catch (_) {
        sdpMap = null;
      } finally {
        if (identical(_pendingOfferSdpCompleter, completer)) {
          _pendingOfferSdpCompleter = null;
        }
      }
    }

    if (sdpMap != null && sdpMap['sdp'] != null) {
      final offer = RTCSessionDescription(
          sdpMap['sdp']?.toString(), sdpMap['type']?.toString() ?? 'offer');
      await _pc!.setRemoteDescription(offer);
    } else {
      throw StateError('Missing SDP offer in incoming call payload');
    }

    // Flush buffered candidates
    for (final c in List.of(_pendingCandidates)) {
      try {
        final pc = _pc;
        if (pc != null) {
          await pc.addCandidate(c);
        }
      } catch (e) {
        debugPrint('[Signaling] Error flushing candidate: $e');
      }
    }
    _pendingCandidates.clear();

    final answer = await _pc!.createAnswer(_offerSdpConstraints);
    await _pc!.setLocalDescription(answer);

    // 1. Send CALL_ANSWER via STOMP
    if (_remoteUserId != null && _remoteUserId!.isNotEmpty) {
      _send(_remoteUserId!, {
        'type': SignalType.callAnswer.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'sdp': answer.toMap(),
      });
    }

    // 2. Perform ONE single REST acceptance operation with answer SDP & deviceId
    if (_callSessionId != null && _callSessionId!.isNotEmpty) {
      final action = offerMsg['isCallWaiting'] == true ? 'answer-and-end-current' : 'accept';
      async.unawaited(CallKitService.postCallAction(
        action,
        _callSessionId!,
        sdp: answer.toMap(),
      ));
    }
  }

  Map<String, dynamic>? _extractSdpMap(Map<String, dynamic> payload) {
    final rawSdp = payload['sdp'];
    if (rawSdp is Map<String, dynamic>) {
      return rawSdp;
    }
    if (rawSdp is Map) {
      return rawSdp.map((k, v) => MapEntry(k.toString(), v));
    }
    if (rawSdp is String && rawSdp.isNotEmpty) {
      if (rawSdp.trim().startsWith('{')) {
        try {
          final decoded = jsonDecode(rawSdp);
          if (decoded is Map) {
            return decoded.map((k, v) => MapEntry(k.toString(), v));
          }
        } catch (_) {}
      } else {
        return {
          'type': payload['sdpType']?.toString() ?? 'offer',
          'sdp': rawSdp,
        };
      }
    }
    return null;
  }

  Future<void> enableVideo() async {
    if (_pc == null || _localStream == null) return;
    if (_localStream!.getVideoTracks().isNotEmpty) {
      toggleCamera(false);
      return;
    }

    final videoStream = await navigator.mediaDevices.getUserMedia({
      'audio': false,
      'video': {
        'facingMode': 'user',
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      },
    });

    final videoTrack = videoStream.getVideoTracks().first;
    await _localStream!.addTrack(videoTrack);
    await _pc!.addTrack(videoTrack, _localStream!);
    _emitLocalStream(_localStream!);

    if (_remoteUserId != null && _remoteUserId!.isNotEmpty) {
      // CALL_RENEGOTIATE, not CALL_OFFER: a CALL_OFFER makes the server create a brand-new call
      // (and ring the peer again) instead of renegotiating the one in progress.
      await _sendRenegotiationOffer(callType: 'VIDEO');
    }
  }

  void rejectCall(Map<String, dynamic> offerMsg) {
    final sessionId = offerMsg['callSessionId']?.toString() ??
        offerMsg['callId']?.toString() ??
        offerMsg['conversationId']?.toString() ??
        '';
    CallRegistry().markRejected(sessionId);

    final from = offerMsg['fromUserId']?.toString();
    if (from != null) {
      _send(from, {
        'type': SignalType.callReject.wire,
        'fromUserId': localUserId,
        'conversationId': offerMsg['conversationId'],
        'callSessionId': sessionId,
      });
    }
    _setLifecycleState(CallLifecycleState.ended);
  }

  void rejectCallWaiting(Map<String, dynamic> offerMsg) {
    final sessionId = offerMsg['callSessionId']?.toString() ??
        offerMsg['callId']?.toString() ?? '';
    CallRegistry().markRejected(sessionId);

    // The backend has no STOMP handler for /app/call.reject (the frame was silently dropped),
    // so use the REST endpoint that actually exists: POST /api/calls/reject/{id}.
    async.unawaited(CallKitService.postCallAction('reject', sessionId));
  }

  Future<void> endCallSession(Map<String, dynamic> call) async {
    final sessionId = call['callSessionId']?.toString() ??
        call['callId']?.toString() ?? '';
    CallRegistry().remove(sessionId);

    // No STOMP handler for /app/call.end exists on the backend: use POST /api/calls/hangup/{id}.
    await CallKitService.postCallAction('hangup', sessionId);
    _setLifecycleState(CallLifecycleState.ended);
  }

  // ── Hang up ───────────────────────────────────────────────────────────────

  Future<void> hangup() async {
    _sendEndSignalToPeer();
    if (_callSessionId != null) {
      CallRegistry().remove(_callSessionId!);
    }
    await _teardown();
    _isBusyOrCalling = false;
    _setLifecycleState(CallLifecycleState.ended);
  }

  // ── Peer connection lifecycle ─────────────────────────────────────────────

  Future<void> _createPeerConnection() async {
    final iceConfiguration =
        await _resolveIceServers(customIceServers, iceServersProvider);
    if (!iceConfiguration.relayAvailable) iceServersProvider.warnIfNoRelay();
    _pc = await createPeerConnection({
      'iceServers': iceConfiguration.iceServers,
    });

    _pc!.onIceCandidate = (candidate) {
      if (_remoteUserId == null) return;
      _send(_remoteUserId!, {
        'type': SignalType.iceCandidate.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'candidate': candidate.toMap(),
      });
    };

    _pc!.onTrack = (event) {
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
      }
      if (event.streams.isNotEmpty) {
        final stream = event.streams.first;
        for (final t in stream.getAudioTracks()) {
          t.enabled = true;
        }
        _emitRemoteStream(stream);
      } else if (event.track.kind == 'audio' || event.track.kind == 'video') {
        createLocalMediaStream('remote_${event.track.id}').then((ms) {
          ms.addTrack(event.track);
          _emitRemoteStream(ms);
        });
      }
      _setLifecycleState(CallLifecycleState.connected);
    };

    _pc!.onConnectionState = (state) {
      debugPrint('[WebRTC] connection state: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnecting) {
        _setLifecycleState(CallLifecycleState.connecting);
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _iceRestartDelayTimer?.cancel();
        _iceRestartDelayTimer = null;
        _setLifecycleState(CallLifecycleState.connected);
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _handleTemporaryDisconnection();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _endCallBecauseNetworkFailed();
      }
    };
  }

  void _handleTemporaryDisconnection() {
    _setLifecycleState(CallLifecycleState.reconnecting);
    _reconnectTimer?.cancel();
    _iceRestartDelayTimer?.cancel();

    // Give iOS WebKit / Safari a brief 2.5s window to settle audio route
    // changes (ringtone playback -> PlayAndRecord mic) before sending an ICE
    // restart renegotiation offer.
    _iceRestartDelayTimer = async.Timer(const Duration(milliseconds: 2500), () {
      if (_lifecycleState == CallLifecycleState.reconnecting && _pc != null) {
        _attemptIceRestart();
      }
    });

    // Set bounded 15-second timeout
    _reconnectTimer = async.Timer(_maxReconnectDuration, () {
      if (_lifecycleState == CallLifecycleState.reconnecting) {
        debugPrint('[WebRTC] Reconnection timeout reached (15s). Terminating call.');
        _endCallBecauseNetworkFailed();
      }
    });
  }

  Future<void> _attemptIceRestart() async {
    if (_pc == null || _remoteUserId == null) return;
    debugPrint('[WebRTC] Attempting ICE restart...');
    await _sendRenegotiationOffer(iceRestart: true);
  }

  /// Sends an offer for the call that is ALREADY running (ICE restart / adding video) as
  /// CALL_RENEGOTIATE. It is relayed to the peer untouched and never creates a new call.
  Future<void> _sendRenegotiationOffer({
    bool iceRestart = false,
    String? callType,
  }) async {
    final pc = _pc;
    final peer = _remoteUserId;
    if (pc == null || peer == null || peer.isEmpty || _makingOffer) return;
    _makingOffer = true;
    try {
      final offer = await pc.createOffer({
        if (iceRestart) 'iceRestart': true,
        ..._offerSdpConstraints,
      });
      await pc.setLocalDescription(offer);
      _send(peer, {
        'type': 'CALL_RENEGOTIATE',
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        if (callType != null) 'callType': callType,
        'isIceRestart': iceRestart,
        'sdp': offer.toMap(),
      });
    } catch (e) {
      debugPrint('[WebRTC] Renegotiation offer failed: $e');
    } finally {
      _makingOffer = false;
    }
  }

  /// Handles CALL_RENEGOTIATE from the peer: an offer (ICE restart / video added) or the
  /// answer to our own renegotiation offer. Uses the "perfect negotiation" rule when both
  /// sides offer at once: the CALLER is impolite (ignores the incoming offer), the CALLEE is
  /// polite (rolls back its own offer and accepts the incoming one).
  /// Re-sends the pending SDP offer via CALL_RENEGOTIATE (with isRingRetry=true)
  /// when an offline callee comes online while we are still ringing.
  Future<void> resendOfferForOnlineCallee() async {
    final pc = _pc;
    final peer = _remoteUserId;
    if (!_isOffer ||
        _lifecycleState != CallLifecycleState.outgoingRinging ||
        pc == null ||
        peer == null ||
        peer.isEmpty) {
      return;
    }
    try {
      final localDesc = await pc.getLocalDescription();
      if (localDesc == null || localDesc.sdp == null || localDesc.sdp!.isEmpty) {
        return;
      }
      _send(peer, {
        'type': 'CALL_RENEGOTIATE',
        'isRingRetry': true,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        'callType': _isVideoCall ? 'VIDEO' : 'AUDIO',
        'sdp': localDesc.toMap(),
      });
    } catch (e) {
      debugPrint('[Signaling] resendOfferForOnlineCallee failed: $e');
    }
  }

  Future<void> _handleRenegotiate(Map<String, dynamic> msg) async {
    final pc = _pc;
    final peer = _remoteUserId;

    final raw = msg['sdp'];
    if (raw is! Map) return;
    final sdpMap = raw.map((k, v) => MapEntry(k.toString(), v));
    final sdp = sdpMap['sdp']?.toString();
    if (sdp == null || sdp.isEmpty) return;
    final type = sdpMap['type']?.toString() ?? 'offer';

    // Callee was offline when CALL_OFFER was first sent and just came online:
    // treat the retried offer as an incoming call so IncomingCallScreen appears.
    if (pc == null &&
        !_isBusyOrCalling &&
        msg['isRingRetry'] == true &&
        type == 'offer') {
      final fromId = (msg['fromUserId'] ?? msg['callerUserId'])?.toString();
      if (fromId != null && fromId.isNotEmpty && fromId != localUserId) {
        _emitIncomingCall(msg);
      }
      return;
    }

    if (pc == null || peer == null || peer.isEmpty) return;

    final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
    if (_isStaleForCurrentCall(sid)) return;

    try {
      if (type == 'answer') {
        if (pc.signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        }
        return;
      }

      final collision = _makingOffer ||
          pc.signalingState != RTCSignalingState.RTCSignalingStateStable;
      if (collision && _isOffer) {
        debugPrint('[WebRTC] Renegotiation glare: ignoring incoming offer (impolite peer)');
        return;
      }
      if (collision) {
        await pc.setLocalDescription(RTCSessionDescription(null, 'rollback'));
      }

      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      final answer = await pc.createAnswer(_offerSdpConstraints);
      await pc.setLocalDescription(answer);
      _send(peer, {
        'type': 'CALL_RENEGOTIATE',
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        'sdp': answer.toMap(),
      });
    } catch (e) {
      debugPrint('[WebRTC] Renegotiation handling failed: $e');
    }
  }

  void _handleAnswer(Map<String, dynamic> msg) async {
    await CallRingtoneService.stop();

    _adoptServerSessionId(msg);
    if (_callSessionId != null && _callSessionId!.isNotEmpty) {
      async.unawaited(CallKitService.markCallConnected(_callSessionId!));
    }

    final sdpMap = msg['sdp'] as Map<String, dynamic>?;
    if (sdpMap == null || _pc == null) return;

    // The server can deliver the same answer twice (STOMP CALL_ANSWER + the REST accept).
    // The second one arrives in state "stable" and setRemoteDescription would throw.
    if (_pc!.signalingState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
      debugPrint('[Signaling] Ignoring duplicate CALL_ANSWER (state ${_pc!.signalingState})');
      return;
    }
    final answer = RTCSessionDescription(
        sdpMap['sdp']?.toString(), sdpMap['type']?.toString());
    try {
      await _pc!.setRemoteDescription(answer);
    } catch (e) {
      debugPrint('[Signaling] setRemoteDescription(answer) failed: $e');
      return;
    }

    _setLifecycleState(CallLifecycleState.connecting);

    for (final c in List.of(_pendingCandidates)) {
      final pc = _pc;
      if (pc != null) {
        await pc.addCandidate(c);
      }
    }
    _pendingCandidates.clear();
  }

  void _handleRemoteCandidate(Map<String, dynamic> msg) async {
    final c = msg['candidate'] as Map<String, dynamic>?;
    if (c == null) return;
    final candidate = RTCIceCandidate(
      c['candidate']?.toString() ?? '',
      c['sdpMid']?.toString(),
      c['sdpMLineIndex'] is int
          ? c['sdpMLineIndex'] as int
          : int.tryParse(c['sdpMLineIndex']?.toString() ?? '0') ?? 0,
    );

    final pc = _pc;
    if (pc != null && await pc.getRemoteDescription() != null) {
      try {
        await pc.addCandidate(candidate);
        debugPrint('[Signaling] Successfully added ICE candidate');
      } catch (e) {
        debugPrint('[Signaling] Error adding candidate: $e');
        _pendingCandidates.add(candidate);
      }
    } else {
      _pendingCandidates.add(candidate);
    }
  }

  Future<MediaStream> _getUserMedia({required bool video}) async {
    final audioConstraints = {
      'echoCancellation': true,
      'noiseSuppression': true,
      'autoGainControl': true,
    };
    if (video) {
      try {
        final stream = await navigator.mediaDevices.getUserMedia({
          'audio': audioConstraints,
          'video': {
            'facingMode': 'user',
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
          },
        });
        for (final t in stream.getAudioTracks()) {
          t.enabled = true;
        }
        return stream;
      } catch (e) {
        debugPrint(
          '[WebRTC] Camera getUserMedia failed ($e); falling back to audio.',
        );
      }
    }

    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': audioConstraints,
        'video': false,
      });
      for (final t in stream.getAudioTracks()) {
        t.enabled = true;
      }
      return stream;
    } catch (e) {
      if (kIsWeb) {
        // Fallback for iOS Safari WebKit constraints rejection.
        final stream = await navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': false,
        });
        for (final t in stream.getAudioTracks()) {
          t.enabled = true;
        }
        return stream;
      }
      rethrow;
    }
  }

  Future<void> _teardown() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _iceRestartDelayTimer?.cancel();
    _iceRestartDelayTimer = null;
    _stopHeartbeat();
    _makingOffer = false;
    _pendingCandidates.clear();
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _localStream = null;
    _remoteStream = null;
    await _pc?.close();
    _pc = null;
    _remoteUserId = null;
    _conversationId = null;
    _callSessionId = null;
    _setLifecycleState(CallLifecycleState.idle);
  }

  Future<void> resetForCallWaiting() async {
    await _teardown();
    _isBusyOrCalling = false;
  }

  void toggleMute(bool muted) {
    _localStream?.getAudioTracks().forEach((t) => t.enabled = !muted);
  }

  void toggleCamera(bool cameraOff) {
    _localStream?.getVideoTracks().forEach((t) => t.enabled = !cameraOff);
  }

  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    await Helper.switchCamera(tracks.first);
  }

  void dispose() {
    _teardown();
    _isBusyOrCalling = false;
    if (!onLifecycleChanged.isClosed) onLifecycleChanged.close();
    if (!onRemoteStream.isClosed) onRemoteStream.close();
    if (!onLocalStream.isClosed) onLocalStream.close();
    if (!onIncomingCall.isClosed) onIncomingCall.close();
    if (!onCallEnded.isClosed) onCallEnded.close();
    if (!onCallBusy.isClosed) onCallBusy.close();
    if (!onCallStateSync.isClosed) onCallStateSync.close();
    if (!onCallCollision.isClosed) onCallCollision.close();
    if (!onCancelRinging.isClosed) onCancelRinging.close();
    if (!onCallWaiting.isClosed) onCallWaiting.close();
    if (!onCallMergedActive.isClosed) onCallMergedActive.close();
    if (!onTakeoverRequest.isClosed) onTakeoverRequest.close();
    if (!onTakeoverPending.isClosed) onTakeoverPending.close();
    if (!onTakeoverResult.isClosed) onTakeoverResult.close();
    if (!onCalleeRinging.isClosed) onCalleeRinging.close();
    if (!onCalleeOffline.isClosed) onCalleeOffline.close();
  }
}