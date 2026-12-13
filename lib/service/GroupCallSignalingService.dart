import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:stomp_dart_client/stomp_frame.dart';

import 'CallDeviceIdentity.dart';
import 'CallKitService.dart';
import 'CallRegistry.dart';
import 'StompService.dart';
import 'IceServersProvider.dart';

const _offerConstraints = {
  'mandatory': {'OfferToReceiveAudio': true, 'OfferToReceiveVideo': true},
  'optional': [],
};

const _videoConstraints = {
  'facingMode': 'user',
  'width': {'ideal': 640},
  'height': {'ideal': 480},
};

/// One active participant in the group call.
/// Only members who have explicitly joined are tracked here.
class GroupParticipant {
  final String userId;
  String username;
  RTCPeerConnection? pc;
  MediaStream? remoteStream;
  final RTCVideoRenderer renderer;
  bool connected;

  /// True while the remote person is actually sending camera video
  /// (updated by offer/join payloads and VIDEO_STATE messages).
  bool videoOn = false;

  /// Local tracks have already been added to [pc] (first negotiation done).
  bool tracksAdded = false;

  GroupParticipant({required this.userId, required this.username})
      : renderer = RTCVideoRenderer(),
        connected = false;

  Future<void> init() => renderer.initialize();

  Future<void> dispose() async {
    await pc?.close();
    remoteStream?.dispose();
    renderer.dispose();
  }
}

/// Mesh-topology group call signaling with explicit join flow.
class GroupCallSignalingService {
  final StompService stomp;
  final String localUserId;
  final String localUsername;
  final String conversationId;

  bool video;
  final List<String> memberUserIds;
  final IceServersProvider iceServersProvider;

  GroupCallSignalingService({
    required this.stomp,
    required this.localUserId,
    this.localUsername = '',
    required this.conversationId,
    required this.video,
    this.memberUserIds = const [],
    this.callSessionId,
    IceServersProvider? iceServersProvider,
  }) : iceServersProvider = iceServersProvider ?? IceServersProvider() {
    // The backend creates a real group-call session id (different from the
    // conversation id). Use it when the caller/joiner already received it;
    // otherwise keep the conversation id until GROUP_CALL_STARTED arrives.
    _callSessionId = (callSessionId?.isNotEmpty ?? false)
        ? callSessionId!
        : conversationId;
  }

  /// Real backend group-call session id, when known.
  final String? callSessionId;

  // ── State ──────────────────────────────────────────────────────────────────
  MediaStream? _localStream;

  /// Only participants who have JOINED the call.
  final Map<String, GroupParticipant> _activeParticipants = {};

  /// Guards against concurrent _getOrCreateParticipant calls for the same peer.
  final Map<String, Future<GroupParticipant>> _creatingParticipants = {};

  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  final Map<String, Timer> _disconnectTimers = {};
  Timer? _heartbeatTimer;
  static const Duration _heartbeatInterval = Duration(seconds: 10);
  static const Duration _disconnectGrace = Duration(seconds: 8);

  String? _callerId; // who started the call
  late String _callSessionId;
  bool _isBusyOrCalling = false;
  bool _disposed = false;
  bool get isBusyOrCalling => _isBusyOrCalling;

  // ── Public streams ─────────────────────────────────────────────────────────
  final StreamController<void> onParticipantsChanged =
  StreamController.broadcast();

  final StreamController<MediaStream> onLocalStream =
  StreamController.broadcast();

  final StreamController<String> onParticipantDeclined =
  StreamController.broadcast();

  final StreamController<Map<String, dynamic>> onCallWaiting =
  StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> onCallBusy =
  StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> onCancelRinging =
  StreamController<Map<String, dynamic>>.broadcast();

  List<GroupParticipant> get participants =>
      List.unmodifiable(_activeParticipants.values);

  MediaStream? get localStream => _localStream;

  bool get hasLocalVideo => _localStream?.getVideoTracks().isNotEmpty ?? false;

  bool get _cameraOn =>
      _localStream?.getVideoTracks().any((t) => t.enabled) ?? false;

  // ── Caller: start the call ─────────────────────────────────────────────────
  Future<void> startCall() async {
    if (_isBusyOrCalling) {
      if (!onCallBusy.isClosed) {
        onCallBusy.add(const {'type': 'CALL_REJECTED_BUSY'});
      }
      return;
    }
    _isBusyOrCalling = true;
    _callerId = localUserId;
    _callSessionId = conversationId;
    await CallDeviceIdentity.getOrCreate();
    _localStream = await _getUserMedia();
    if (!onLocalStream.isClosed) onLocalStream.add(_localStream!);

    stomp.subscribeToSignaling(_onPrivateFrame);
    stomp.subscribeToGroupCallTopic(conversationId, _onGroupFrame);

    final groupPayload = {
      'type': 'GROUP_CALL_STARTED',
      'callSessionId': _callSessionId,
      'conversationId': conversationId,
      'callType': video ? 'VIDEO' : 'AUDIO',
      'callerUserId': localUserId,
      'fromUserId': localUserId,
      'isGroup': true,
    };

    // One broadcast is enough: the backend relays it to the conversation
    // topic and to every member's /user/queue/signal. Sending a private copy
    // as well caused duplicate incoming-call payloads (one with the temporary
    // conversation-id session, one with the real backend session id).
    stomp.sendGroupSignal(conversationId, groupPayload);

    debugPrint('[GroupCall] GROUP_CALL_STARTED broadcast sent for $conversationId');
  }

  // ── Callee: join an existing call ──────────────────────────────────────────
  Future<void> joinExistingCall({
    required String callerUserId,
    required String callerUsername,
  }) async {
    _callerId = callerUserId;
    // Keep the real backend session id received with the incoming call; only
    // fall back to the conversation id when it is unknown.
    if ((callSessionId?.isNotEmpty ?? false)) {
      _callSessionId = callSessionId!;
    }
    await CallDeviceIdentity.getOrCreate();
    _localStream ??= await _getUserMedia();
    if (!onLocalStream.isClosed) onLocalStream.add(_localStream!);

    stomp.subscribeToSignaling(_onPrivateFrame);
    stomp.subscribeToGroupCallTopic(conversationId, _onGroupFrame);

    // Broadcast the join instead of sending it only to the caller. Every
    // participant who is already in the mesh has to open a peer connection to
    // the newcomer; otherwise the newcomer can hear the caller but not the
    // other members (the classic 3+ participant group-call bug).
    stomp.sendGroupSignal(conversationId, {
      'type': 'JOIN_CALL',
      'fromUserId': localUserId,
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'callType': video ? 'VIDEO' : 'AUDIO',
      'videoOn': _cameraOn,
      'isGroup': true,
      'joinerUsername': _usernameOf(localUserId),
      'targetCallerId': callerUserId,
    });
    debugPrint('[GroupCall] JOIN_CALL broadcast for $conversationId');
  }

  // ── Mid-call: upgrade voice → video ────────────────────────────────────────
  Future<void> enableVideo() async {
    if (hasLocalVideo) {
      toggleCamera(false);
      return;
    }

    final cam = await navigator.mediaDevices.getUserMedia({
      'audio': false,
      'video': _videoConstraints,
    });
    final track = cam.getVideoTracks().first;

    _localStream ??= await navigator.mediaDevices
        .getUserMedia({'audio': true, 'video': false});
    await _localStream!.addTrack(track);
    video = true;

    for (final p in _activeParticipants.values) {
      final pc = p.pc;
      if (pc == null) continue;
      try {
        await pc.addTrack(track, _localStream!);
        await _renegotiate(p);
      } catch (e) {
        debugPrint('[GroupCall] renegotiate with ${p.userId} failed: $e');
      }
    }

    _sendVideoState(true);
    onLocalStream.add(_localStream!);
  }

  void _startHeartbeat() {
    _heartbeatTimer ??= Timer.periodic(_heartbeatInterval, (_) {
      if (_disposed || _callSessionId.isEmpty) return;
      if (_callerId == localUserId && _callSessionId == conversationId) return;
      final target = _callerId ?? localUserId;
      stomp.sendSignal(target, {
        'type': 'CALL_HEARTBEAT',
        'fromUserId': localUserId,
        'conversationId': conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        'isGroup': true,
      });
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _adoptSessionId(Map<String, dynamic> msg) {
    final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
    if (sid.isEmpty || sid == _callSessionId) return;
    final conv = msg['conversationId']?.toString() ?? '';
    if (conv.isNotEmpty && conv != conversationId) return;
    debugPrint('[GroupCall] Adopted server call session id $sid');
    _callSessionId = sid;
  }

  Map<String, dynamic>? _parseSdpMap(dynamic rawSdp, [String? fallbackType]) {
    if (rawSdp is Map<String, dynamic>) return rawSdp;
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
      }
      return {'type': fallbackType ?? 'offer', 'sdp': rawSdp};
    }
    return null;
  }

  Future<void> _renegotiate(GroupParticipant p) async {
    final pc = p.pc;
    if (pc == null || _disposed) return;
    final offer = await pc.createOffer(_offerConstraints);
    await pc.setLocalDescription(offer);
    // Use CALL_RENEGOTIATE (not CALL_OFFER) so the server relays the peer SDP
    // untouched instead of creating a new 1-on-1 call session and rejecting it
    // with CALL_REJECTED_BUSY / ACCOUNT_BUSY_ON_ANOTHER_DEVICE.
    stomp.sendSignal(p.userId, {
      'type': 'CALL_RENEGOTIATE',
      'fromUserId': localUserId,
      'senderUsername': _usernameOf(localUserId),
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'callId': _callSessionId,
      'callType': video ? 'VIDEO' : 'AUDIO',
      'videoOn': _cameraOn,
      'sdp': offer.toMap(),
      'isGroup': true,
    });
  }

  void _sendVideoState(bool on) {
    for (final p in _activeParticipants.values) {
      stomp.sendSignal(p.userId, {
        'type': 'VIDEO_STATE',
        'fromUserId': localUserId,
        'conversationId': conversationId,
        'videoOn': on,
        'isGroup': true,
      });
    }
  }

  // ── Leave ──────────────────────────────────────────────────────────────────
  Future<void> leave() async {
    if (_disposed) return;
    _disposed = true;
    _stopHeartbeat();

    for (final p in _activeParticipants.values) {
      stomp.sendSignal(p.userId, {
        'type': 'LEAVE_CALL',
        'fromUserId': localUserId,
        'conversationId': conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        'isGroup': true,
      });
    }
    if (localUserId == _callerId && _activeParticipants.isEmpty) {
      for (final mId in memberUserIds) {
        if (mId.isNotEmpty && mId != localUserId) {
          stomp.sendSignal(mId, {
            'type': 'CANCEL_RINGING',
            'fromUserId': localUserId,
            'conversationId': conversationId,
            'callSessionId': _callSessionId,
            'callId': _callSessionId,
            'isGroup': true,
          });
        }
      }
    }
    stomp.sendGroupSignal(conversationId, {
      'type': 'LEAVE_CALL',
      'fromUserId': localUserId,
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'callId': _callSessionId,
      'callerUserId': _callerId ?? localUserId,
      'isGroup': true,
    });

    // End any server-side call session created for this group call so the
    // account is not left marked as active/busy on the next call attempt.
    final sidToEnd = _callSessionId;
    CallRegistry().remove(sidToEnd);
    CallRegistry().remove(conversationId);

    _isBusyOrCalling = false;
    await _teardown();

    if (sidToEnd.isNotEmpty) {
      await CallKitService.postCallAction('hangup', sidToEnd);
    }
    if (conversationId.isNotEmpty && conversationId != sidToEnd) {
      await CallKitService.postCallAction('hangup', conversationId);
    }
  }

  // ── Signal frame routing ───────────────────────────────────────────────────
  void _onPrivateFrame(StompFrame frame) {
    if (_disposed || frame.body == null) return;
    Map<String, dynamic> msg;
    try {
      msg = json.decode(frame.body!) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = msg['type']?.toString().toUpperCase();
    final from = (msg['fromUserId'] ?? msg['callerUserId'])?.toString() ?? '';
    final conv = msg['conversationId']?.toString() ?? '';

    if (type == 'CALL_SESSION_CREATED') {
      final dev = msg['deviceId']?.toString() ?? '';
      if (dev.isEmpty || dev == CallDeviceIdentity.cachedId) {
        _adoptSessionId(msg);
      }
      return;
    }

    if (type == 'CALL_REJECTED_BUSY' ||
        type == 'ACCOUNT_BUSY_ON_ANOTHER_DEVICE' ||
        type == 'CALL_REJECTED_PERMISSION') {
      if (conv.isNotEmpty && conv != conversationId) return;
      _isBusyOrCalling = false;
      if (!onCallBusy.isClosed) onCallBusy.add(msg);
      return;
    }

    if (conv.isNotEmpty && conv != conversationId) return;

    if (type == 'CANCEL_RINGING') {
      if (!onCancelRinging.isClosed) onCancelRinging.add(msg);
      return;
    }
    if (type == 'CALL_ENDED' || type == 'CALL-ENDED') {
      final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
      if (sid.isNotEmpty &&
          _callSessionId != conversationId &&
          sid != _callSessionId) {
        return;
      }
      if (!onCancelRinging.isClosed) onCancelRinging.add(msg);
      return;
    }
    if (type == 'INCOMING_CALL' || type == 'CALL_OFFER') {
      if (msg['isCallWaiting'] == true ||
          msg['isCallWaiting']?.toString() == 'true') {
        if (!onCallWaiting.isClosed) onCallWaiting.add(msg);
        return;
      }
    }

    if (msg['isGroup'] == false || msg['isGroup']?.toString() == 'false') {
      return;
    }

    _adoptSessionId(msg);

    switch (type) {
      case 'JOIN_CALL':
        if (from.isNotEmpty && from != localUserId) {
          _handleJoin(from, msg);
        }
        break;
      case 'CALL_RENEGOTIATE':
        if (from.isEmpty || from == localUserId) break;
        final sdpMap = _parseSdpMap(msg['sdp']);
        final sdpType = sdpMap?['type']?.toString();
        if (sdpType == 'answer') {
          _handleAnswer(from, msg);
        } else {
          _handleOffer(from, msg);
        }
        break;
      case 'CALL_OFFER':
        if (from.isNotEmpty && from != localUserId) _handleOffer(from, msg);
        break;
      case 'CALL_ANSWER':
        if (from.isNotEmpty && from != localUserId) _handleAnswer(from, msg);
        break;
      case 'ICE_CANDIDATE':
        if (from.isNotEmpty && from != localUserId) _handleIce(from, msg);
        break;
      case 'VIDEO_STATE':
        if (from.isNotEmpty && from != localUserId) _handleVideoState(from, msg);
        break;
      case 'CALL_HANGUP':
      case 'LEAVE_CALL':
        if (from.isNotEmpty && from != localUserId) _removeParticipant(from);
        break;
      case 'DECLINE_CALL':
        if (from.isNotEmpty && from != localUserId) _handleDecline(from, msg);
        break;
    }
  }

  void _onGroupFrame(StompFrame frame) {
    if (frame.body == null) return;
    Map<String, dynamic> msg;
    try {
      msg = json.decode(frame.body!) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = msg['type']?.toString();
    final from = msg['fromUserId']?.toString() ?? '';

    if (type == 'GROUP_CALL_STARTED') {
      // The backend rewrites the payload with the real session id and echoes it
      // on the conversation topic — including to the caller. Adopt it before
      // the self-filter, otherwise the caller keeps sending the conversation id
      // as its callSessionId and the server can never find/end the session.
      final sid = (msg['callSessionId'] ?? msg['callId'])?.toString() ?? '';
      if (sid.isNotEmpty) _callSessionId = sid;
      return;
    }
    if (from == localUserId) return;
    if (type == 'JOIN_CALL') {
      // Every existing participant (not just the caller) connects to the
      // newcomer so the mesh stays fully connected.
      _handleJoin(from, msg);
      return;
    }
    if (type == 'LEAVE_CALL' || type == 'CALL_HANGUP') {
      _removeParticipant(from);
    }
  }

  // ── Peer connection lifecycle ──────────────────────────────────────────────
  void _handleJoin(String from, Map<String, dynamic> msg) async {
    final username = msg['joinerUsername']?.toString() ?? from;
    debugPrint('[GroupCall] $from ($username) joined — creating offer');

    final existing = _activeParticipants[from];
    if (existing?.pc != null &&
        existing!.pc!.signalingState !=
            RTCSignalingState.RTCSignalingStateStable) {
      // A duplicate JOIN_CALL arrived while we are already negotiating with
      // this participant; creating another offer would break the state.
      debugPrint('[GroupCall] already negotiating with $from — ignoring join');
      return;
    }

    final p = await _getOrCreateParticipant(from, username);
    if (msg['videoOn'] is bool) p.videoOn = msg['videoOn'] as bool;

    if (!p.tracksAdded) {
      for (final t in _localStream!.getTracks()) {
        await p.pc!.addTrack(t, _localStream!);
      }
      p.tracksAdded = true;
    }

    await _renegotiate(p);
    if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
  }

  void _handleOffer(String from, Map<String, dynamic> msg) async {
    debugPrint('[GroupCall] received CALL_OFFER from $from');
    final username = (msg['senderUsername'] ?? msg['joinerUsername'])?.toString() ?? from;
    final p = await _getOrCreateParticipant(from, username);
    final pc = p.pc!;
    if (msg['videoOn'] is bool) p.videoOn = msg['videoOn'] as bool;

    // The backend delivers a group signal both on the conversation topic and
    // on every member's private queue, so the same offer is seen twice.
    // Applying an offer twice throws "Called in wrong state" and drops ICE.
    if (pc.signalingState == RTCSignalingState.RTCSignalingStateHaveRemoteOffer) {
      debugPrint('[GroupCall] ignoring duplicate offer from $from');
      return;
    }

    if (pc.signalingState ==
        RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
      final polite = localUserId != _callerId;
      if (!polite) {
        debugPrint('[GroupCall] offer collision with $from — ignoring');
        return;
      }
      await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
    }

    if (!p.tracksAdded) {
      for (final t in _localStream!.getTracks()) {
        await pc.addTrack(t, _localStream!);
      }
      p.tracksAdded = true;
    }

    final sdpMap = _parseSdpMap(
      msg['sdp'],
      msg['sdpType']?.toString() ?? 'offer',
    );
    if (sdpMap != null) {
      await pc.setRemoteDescription(RTCSessionDescription(
        sdpMap['sdp']?.toString(),
        sdpMap['type']?.toString(),
      ));
    }

    final answer = await pc.createAnswer(_offerConstraints);
    await pc.setLocalDescription(answer);

    for (final c in _pendingCandidates[from] ?? []) {
      try {
        await pc.addCandidate(c);
      } catch (e) {
        debugPrint('[GroupCall] Error adding candidate in offer: $e');
      }
    }
    _pendingCandidates[from] = [];

    final replyType =
        msg['type']?.toString() == 'CALL_OFFER' ? 'CALL_ANSWER' : 'CALL_RENEGOTIATE';
    stomp.sendSignal(from, {
      'type': replyType,
      'fromUserId': localUserId,
      'senderUsername': _usernameOf(localUserId),
      'conversationId': conversationId,
      'callSessionId': _callSessionId,
      'callId': _callSessionId,
      'sdp': answer.toMap(),
      'isGroup': true,
    });
    if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
  }

  void _handleAnswer(String from, Map<String, dynamic> msg) async {
    final p = _activeParticipants[from];
    if (p == null || p.pc == null) return; // Null-safety check added
    final sdpMap = _parseSdpMap(
      msg['sdp'],
      msg['sdpType']?.toString() ?? 'answer',
    );
    if (sdpMap == null) return;

    // The same answer can arrive twice (topic + user queue); applying it when
    // we are already stable throws and loses the pending ICE candidates.
    if (p.pc!.signalingState !=
        RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
      debugPrint('[GroupCall] ignoring duplicate answer from $from '
          '(${p.pc!.signalingState})');
      return;
    }

    try {
      await p.pc!.setRemoteDescription(RTCSessionDescription(
        sdpMap['sdp']?.toString(),
        sdpMap['type']?.toString(),
      ));
      for (final c in _pendingCandidates[from] ?? []) {
        await p.pc!.addCandidate(c);
      }
      _pendingCandidates[from] = [];
    } catch (e) {
      debugPrint('[GroupCall] _handleAnswer error with $from: $e');
    }
  }

  void _handleIce(String from, Map<String, dynamic> msg) async {
    final c = msg['candidate'] as Map<String, dynamic>?;
    if (c == null) return;
    final candidate = RTCIceCandidate(
      c['candidate']?.toString() ?? '',
      c['sdpMid']?.toString(),
      c['sdpMLineIndex'] is int ? c['sdpMLineIndex'] as int : 0,
    );
    final p = _activeParticipants[from];
    if (p?.pc == null) {
      _pendingCandidates.putIfAbsent(from, () => []).add(candidate);
      return;
    }
    try {
      await p!.pc!.addCandidate(candidate);
    } catch (_) {
      _pendingCandidates.putIfAbsent(from, () => []).add(candidate);
    }
  }

  void _handleVideoState(String from, Map<String, dynamic> msg) {
    final p = _activeParticipants[from];
    if (p == null) return;
    p.videoOn = msg['videoOn'] == true;
    if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
  }

  Future<GroupParticipant> _getOrCreateParticipant(
      String userId, String username) async {
    final existing = _activeParticipants[userId];
    if (existing != null) {
      if (username.isNotEmpty &&
          username != userId &&
          (existing.username.isEmpty || existing.username == userId)) {
        existing.username = username;
      }
      if (existing.pc != null) {
        return existing;
      }
    }
    final inFlight = _creatingParticipants[userId];
    if (inFlight != null) {
      return inFlight;
    }

    final future = () async {
      var p = _activeParticipants[userId];
      if (p == null) {
        p = GroupParticipant(userId: userId, username: username);
        await p.init();
        _activeParticipants[userId] = p;
        _pendingCandidates.putIfAbsent(userId, () => []);
      }
      if (p.pc == null) await _createPeerConnection(p);
      return p;
    }();

    _creatingParticipants[userId] = future;
    try {
      return await future;
    } finally {
      _creatingParticipants.remove(userId);
    }
  }

  Future<void> _createPeerConnection(GroupParticipant p) async {
    final iceConfiguration = await iceServersProvider.load();
    if (!iceConfiguration.relayAvailable) iceServersProvider.warnIfNoRelay();
    final pc = await createPeerConnection({
      'iceServers': iceConfiguration.iceServers,
    });
    p.pc = pc;

    pc.onIceCandidate = (c) {
      if (_disposed || c.candidate == null || c.candidate!.isEmpty) return;
      stomp.sendSignal(p.userId, {
        'type': 'ICE_CANDIDATE',
        'fromUserId': localUserId,
        'conversationId': conversationId,
        'callSessionId': _callSessionId,
        'callId': _callSessionId,
        'isGroup': true,
        'candidate': c.toMap(),
      });
    };

    pc.onTrack = (event) async {
      if (_disposed) return;
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
      }
      MediaStream stream;
      if (event.streams.isNotEmpty) {
        stream = event.streams.first;
      } else {
        p.remoteStream ??= await createLocalMediaStream('remote_${p.userId}');
        p.remoteStream!.addTrack(event.track);
        stream = p.remoteStream!;
      }
      for (final t in stream.getAudioTracks()) {
        t.enabled = true;
      }
      p.remoteStream = stream;

      if (event.track.kind == 'video') {
        p.videoOn = true;
      }
      p.renderer.srcObject = stream;
      p.connected = true;
      _startHeartbeat();
      if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
    };

    pc.onConnectionState = (state) {
      debugPrint('[GroupCall] ${p.userId} connection state: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _disconnectTimers.remove(p.userId)?.cancel();
        p.connected = true;
        _startHeartbeat();
        if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _disconnectTimers[p.userId]?.cancel();
        _disconnectTimers[p.userId] = Timer(_disconnectGrace, () {
          _disconnectTimers.remove(p.userId);
          if (!_disposed && _activeParticipants.containsKey(p.userId)) {
            _removeParticipant(p.userId);
          }
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _disconnectTimers.remove(p.userId)?.cancel();
        _removeParticipant(p.userId);
      }
    };
  }

  void _removeParticipant(String userId) {
    _disconnectTimers.remove(userId)?.cancel();
    final p = _activeParticipants.remove(userId);
    _pendingCandidates.remove(userId);
    p?.dispose();
    if (!onParticipantsChanged.isClosed) onParticipantsChanged.add(null);
    debugPrint('[GroupCall] $userId left/disconnected');
  }

  void _handleDecline(String from, Map<String, dynamic> msg) {
    final name = msg['declinedUsername']?.toString() ?? from;
    _removeParticipant(from);
    if (!onParticipantDeclined.isClosed) onParticipantDeclined.add(name);
    debugPrint('[GroupCall] $from ($name) declined the call');
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  Future<MediaStream> _getUserMedia() async {
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video ? _videoConstraints : false,
    });
    for (final t in stream.getAudioTracks()) {
      t.enabled = true;
    }
    return stream;
  }

  String _usernameOf(String userId) =>
      userId == localUserId && localUsername.isNotEmpty
          ? localUsername
          : userId;

  void toggleMute(bool muted) =>
      _localStream?.getAudioTracks().forEach((t) => t.enabled = !muted);

  void toggleCamera(bool off) {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    for (final t in tracks) {
      t.enabled = !off;
    }
    _sendVideoState(!off);
  }

  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    await Helper.switchCamera(tracks.first);
  }

  Future<void> _teardown() async {
    _stopHeartbeat();
    for (final t in _disconnectTimers.values) {
      t.cancel();
    }
    _disconnectTimers.clear();
    _creatingParticipants.clear();
    stomp.unsubscribeFromSignaling(_onPrivateFrame);
    stomp.unsubscribeFromGroupCallTopic(_onGroupFrame);
    for (final p in _activeParticipants.values) {
      await p.dispose();
    }
    _activeParticipants.clear();
    _pendingCandidates.clear();
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _localStream = null;
    if (!onParticipantsChanged.isClosed) onParticipantsChanged.close();
    if (!onLocalStream.isClosed) onLocalStream.close();
    if (!onParticipantDeclined.isClosed) onParticipantDeclined.close();
    if (!onCallWaiting.isClosed) onCallWaiting.close();
    if (!onCallBusy.isClosed) onCallBusy.close();
    if (!onCancelRinging.isClosed) onCancelRinging.close();
  }
}

