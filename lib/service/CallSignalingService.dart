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

// ── Signal types ──────────────────────────────────────────────────────────────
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
      return SignalType.callCancel;
    case 'CALL_HANGUP':
      return SignalType.callHangup;
    case 'CALL_BUSY':
      return SignalType.callBusy;
    default:
      return null;
  }
}

// ── STUN/TURN configuration ───────────────────────────────────────────────────
Map<String, dynamic> _getIceServersConfig({List<Map<String, String>>? customServers}) {
  if (customServers != null && customServers.isNotEmpty) {
    return {'iceServers': customServers};
  }
  return {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
    ]
  };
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

  CallSignalingService({
    required StompService stomp,
    required this.localUserId,
    this.customIceServers,
  }) : _stomp = stomp;

  StompService get stomp => _stomp;

  // ── State ─────────────────────────────────────────────────────────────────
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  String? _remoteUserId;
  String? _conversationId;
  String? _callSessionId;
  bool _isOffer = false;

  CallLifecycleState _lifecycleState = CallLifecycleState.idle;
  CallLifecycleState get lifecycleState => _lifecycleState;
  String? get currentCallSessionId => _callSessionId;

  MediaStream? get latestLocalStream => _localStream;
  MediaStream? get latestRemoteStream => _remoteStream;

  final List<RTCIceCandidate> _pendingCandidates = [];

  // Bounded reconnection timer
  async.Timer? _reconnectTimer;
  static const Duration _maxReconnectDuration = Duration(seconds: 15);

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

  bool _isBusyOrCalling = false;
  bool get isBusyOrCalling => _isBusyOrCalling;

  void _setLifecycleState(CallLifecycleState newState) {
    if (_lifecycleState == newState) return;
    _lifecycleState = newState;
    debugPrint('[CallLifecycle] State changed to: ${newState.name}');
    if (!onLifecycleChanged.isClosed) onLifecycleChanged.add(newState);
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

  void _emitCallEnded(SignalType type) {
    _setLifecycleState(CallLifecycleState.ended);
    if (!onCallEnded.isClosed) onCallEnded.add(type);
  }

  void listenForIncoming() {
    async.unawaited(CallDeviceIdentity.getOrCreate());
    _stomp.subscribeToSignaling(_onSignalFrame);
  }

  void _onSignalFrame(StompFrame frame) async {
    if (frame.body == null) return;
    Map<String, dynamic> msg;
    try {
      msg = json.decode(frame.body!) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = _parseSignalType(msg['type']?.toString());
    final rawType = msg['type']?.toString().toUpperCase();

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
      if (msg['status'] == 'denied') {
        _isBusyOrCalling = false;
        await _teardown();
      }
      if (!onTakeoverResult.isClosed) onTakeoverResult.add(msg);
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
    if (rawType == 'CANCEL_RINGING') {
      final sid = msg['callSessionId']?.toString() ?? msg['conversationId']?.toString() ?? '';
      CallRegistry().remove(sid);
      if (!onCancelRinging.isClosed) onCancelRinging.add(msg);
      async.unawaited(CallRingtoneService.stop());
      async.unawaited(CallKitService.endAllCalls());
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
    if (rawType == 'PONG' || rawType == 'CALL_STILL_ACTIVE') {
      debugPrint('[Signaling] Received call pulse/pong');
      return;
    }
    if (rawType == 'CALL-ENDED' || rawType == 'CALL_ENDED') {
      final reason = msg['reason']?.toString() ?? 'NORMAL';
      final sid = msg['callSessionId']?.toString() ?? _callSessionId ?? '';
      CallRegistry().remove(sid);
      debugPrint('[Signaling] Call ended by server: $reason');
      await _teardown();
      _isBusyOrCalling = false;
      _emitCallEnded(SignalType.callHangup);
      async.unawaited(CallKitService.endAllCalls());
      return;
    }
    if (rawType == 'CALL_REJECTED_BUSY' ||
        rawType == 'ACCOUNT_BUSY_ON_ANOTHER_DEVICE' ||
        rawType == 'CALL_ANSWER_REJECTED') {
      _isBusyOrCalling = false;
      _setLifecycleState(CallLifecycleState.ended);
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
        final sid = msg['callSessionId']?.toString() ?? _callSessionId ?? '';
        CallRegistry().remove(sid);
        await _teardown();
        _isBusyOrCalling = false;
        _emitCallEnded(type);
        async.unawaited(CallKitService.endAllCalls());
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
    await _teardown();

    _remoteUserId = remoteUserId;
    _conversationId = conversationId;
    _callSessionId = conversationId;
    _isOffer = true;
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

    final savedCandidates = List<RTCIceCandidate>.from(_pendingCandidates);
    await _teardown();
    _pendingCandidates.addAll(savedCandidates);

    _callSessionId = sessionId;
    _remoteUserId = offerMsg['fromUserId']?.toString();
    _conversationId = offerMsg['conversationId']?.toString();
    _isOffer = false;
    _isBusyOrCalling = true;
    _setLifecycleState(CallLifecycleState.connecting);

    final stream = await _getUserMedia(video: video);
    _emitLocalStream(stream);

    await _createPeerConnection();
    _localStream!.getTracks().forEach((t) => _pc!.addTrack(t, _localStream!));

    final rawSdp = offerMsg['sdp'];
    Map<String, dynamic>? sdpMap;
    if (rawSdp is Map<String, dynamic>) {
      sdpMap = rawSdp;
    } else if (rawSdp is Map) {
      sdpMap = rawSdp.map((k, v) => MapEntry(k.toString(), v));
    } else if (rawSdp is String && rawSdp.isNotEmpty) {
      if (rawSdp.trim().startsWith('{')) {
        try {
          sdpMap = jsonDecode(rawSdp) as Map<String, dynamic>;
        } catch (_) {}
      } else {
        sdpMap = {
          'type': offerMsg['sdpType']?.toString() ?? 'offer',
          'sdp': rawSdp,
        };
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
        await _pc!.addCandidate(c);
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
      final offer = await _pc!.createOffer(_offerSdpConstraints);
      await _pc!.setLocalDescription(offer);
      _send(_remoteUserId!, {
        'type': SignalType.callOffer.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'callType': 'VIDEO',
        'sdp': offer.toMap(),
      });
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

    async.unawaited(_stomp.sendCallAction('reject', sessionId,
        payload: <String, dynamic>{
          'fromUserId': localUserId,
          'conversationId': offerMsg['conversationId'],
          'deviceId': CallDeviceIdentity.cachedId,
        }));
  }

  Future<void> endCallSession(Map<String, dynamic> call) async {
    final sessionId = call['callSessionId']?.toString() ??
        call['callId']?.toString() ?? '';
    CallRegistry().remove(sessionId);

    await _stomp.sendCallAction('end', sessionId,
        payload: <String, dynamic>{
          'fromUserId': localUserId,
          'conversationId': call['conversationId'],
          'deviceId': CallDeviceIdentity.cachedId,
        });
    _setLifecycleState(CallLifecycleState.ended);
  }

  // ── Hang up ───────────────────────────────────────────────────────────────

  Future<void> hangup() async {
    if (_remoteUserId != null) {
      _send(_remoteUserId!, {
        'type': _isOffer
            ? SignalType.callCancel.wire
            : SignalType.callHangup.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
      });
    }
    if (_callSessionId != null) {
      CallRegistry().remove(_callSessionId!);
    }
    await _teardown();
    _isBusyOrCalling = false;
    _setLifecycleState(CallLifecycleState.ended);
  }

  // ── Peer connection lifecycle ─────────────────────────────────────────────

  Future<void> _createPeerConnection() async {
    _pc = await createPeerConnection(_getIceServersConfig(customServers: customIceServers));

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
      if (event.streams.isNotEmpty) {
        _emitRemoteStream(event.streams.first);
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
        _setLifecycleState(CallLifecycleState.connected);
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _handleTemporaryDisconnection();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _emitCallEnded(SignalType.callHangup);
        _teardown();
      }
    };
  }

  void _handleTemporaryDisconnection() {
    _setLifecycleState(CallLifecycleState.reconnecting);
    _reconnectTimer?.cancel();

    // Trigger ICE restart attempt
    _attemptIceRestart();

    // Set bounded 15-second timeout
    _reconnectTimer = async.Timer(_maxReconnectDuration, () {
      if (_lifecycleState == CallLifecycleState.reconnecting) {
        debugPrint('[WebRTC] Reconnection timeout reached (15s). Terminating call.');
        _emitCallEnded(SignalType.callHangup);
        _teardown();
      }
    });
  }

  Future<void> _attemptIceRestart() async {
    if (_pc == null || _remoteUserId == null) return;
    try {
      debugPrint('[WebRTC] Attempting ICE restart...');
      final offer = await _pc!.createOffer({'iceRestart': true, ..._offerSdpConstraints});
      await _pc!.setLocalDescription(offer);

      _send(_remoteUserId!, {
        'type': SignalType.callOffer.wire,
        'fromUserId': localUserId,
        'conversationId': _conversationId,
        'callSessionId': _callSessionId,
        'sdp': offer.toMap(),
        'isIceRestart': true,
      });
    } catch (e) {
      debugPrint('[WebRTC] ICE restart offer failed: $e');
    }
  }

  void _handleAnswer(Map<String, dynamic> msg) async {
    await CallRingtoneService.stop();
    await CallKitService.endAllCalls();

    final sdpMap = msg['sdp'] as Map<String, dynamic>?;
    if (sdpMap == null || _pc == null) return;
    final answer = RTCSessionDescription(
        sdpMap['sdp']?.toString(), sdpMap['type']?.toString());
    await _pc!.setRemoteDescription(answer);

    _setLifecycleState(CallLifecycleState.connecting);

    for (final c in List.of(_pendingCandidates)) {
      await _pc!.addCandidate(c);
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

    if (_pc != null && await _pc!.getRemoteDescription() != null) {
      try {
        await _pc!.addCandidate(candidate);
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
    final constraints = {
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
            }
          : false,
    };
    return await navigator.mediaDevices.getUserMedia(constraints);
  }

  Future<void> _teardown() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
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
    await CallKitService.endAllCalls();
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
  }
}
