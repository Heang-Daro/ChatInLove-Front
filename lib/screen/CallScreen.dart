import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/model/CallSessionState.dart';
import 'package:love_in_chat/model/emun/MessageType.dart' as app_msg;
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/CallKitService.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/CallRingtoneService.dart';
import 'package:love_in_chat/service/CallSignalingService.dart';
import 'package:love_in_chat/service/PresenceService.dart';
import 'package:love_in_chat/service/SystemPipService.dart';
import 'call/PiPCallView.dart';
import 'HomeScreen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens
// ─────────────────────────────────────────────────────────────────────────────

class _C {
  static final Color brand = Colors.pinkAccent.shade400;
  static const Color bg = Color(0xFF0D090C);
  static const Color surface = Color(0xFF241820);
  static const Color pipCard = Color(0xFF18191C);
  static const Color danger = Color(0xFFE53935);
  static const Color online = Color(0xFF4CD964);
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
}

class CallScreen extends StatefulWidget {
  final String remoteUserId;
  final String remoteName;
  final String conversationId;
  final bool isVideo;
  final Map<String, dynamic>? incomingOffer; // null = we are the caller
  final CallSignalingService signalingService;

  const CallScreen({
    super.key,
    required this.remoteUserId,
    required this.remoteName,
    required this.conversationId,
    required this.isVideo,
    required this.signalingService,
    this.incomingOffer,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  static const _ringTimeout = Duration(seconds: 45);

  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();

  StreamSubscription? _remoteSub;
  StreamSubscription? _localSub;
  StreamSubscription? _endedSub;
  StreamSubscription? _busySub;
  StreamSubscription? _lifecycleSub;
  StreamSubscription? _calleeRingingSub;
  StreamSubscription? _calleeOfflineSub;
  bool _calleeRingingConfirmed = false;

  AuthProvider? _auth;
  ConversationProvider? _convos;

  bool _muted = false;
  late bool _cameraOff;
  bool _speakerOn = true;
  bool _connected = false;
  bool _ringing = true;
  bool _messageSent = false;
  bool _leaving = false;
  bool _showUi = true;
  bool _minimized = false;
  String? _statusOverride;

  void _onOverlayMinimizeChanged() {
    if (!mounted) return;
    final next = CallOverlayController.isMinimized;
    if (_minimized == next) return;
    setState(() {
      _minimized = next;
      if (!next) _showUi = true;
    });
    if (!next) _scheduleHide();
  }

  bool get _isCaller => widget.incomingOffer == null;

  bool get _hasRemoteVideo {
    if (!_connected) return false;
    final remoteTracks = _remoteRenderer.srcObject?.getVideoTracks() ?? [];
    if (remoteTracks.isEmpty) return false;
    final hasActiveTrack =
        remoteTracks.any((t) => t.enabled && !(t.muted ?? false));
    if (!hasActiveTrack) return false;
    return _remoteRenderer.value.width > 0 && _remoteRenderer.value.height > 0;
  }

  bool get _hasLocalVideo =>
      !_cameraOff && (_localRenderer.srcObject?.getVideoTracks().isNotEmpty ?? false);

  bool get _hasActiveVideo => _connected && (!_cameraOff || _hasRemoteVideo);

  bool get _hasAnyVideoNow =>
      _connected ? (_hasRemoteVideo || _hasLocalVideo || !_cameraOff) : widget.isVideo;

  Duration _elapsed = Duration.zero;
  int? _connectedAtMs;
  bool? _lastSyncedAutoPipVideo;
  bool? _lastSyncedMuted;
  String? _lastSyncedOngoingStatus;
  Timer? _timer;
  Timer? _ringTimer;
  Timer? _hideTimer;

  // ── Call summary message ─────────────────────────────────────────────────

  String _callContent(String outcome) {
    final kind = widget.isVideo ? 'VIDEO' : 'AUDIO';
    return '$kind:$outcome';
  }

  String get _durationLabel {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _statusLabel {
    if (_statusOverride != null) return _statusOverride!;
    if (widget.signalingService.lifecycleState == CallLifecycleState.reconnecting) {
      return 'Reconnecting…';
    }
    if (_connected) return _durationLabel;
    if (_isCaller && _ringing) {
      final isOnline =
          _calleeRingingConfirmed || PresenceService().isOnline(widget.remoteUserId);
      return isOnline ? 'Ringing…' : 'Calling…';
    }
    return 'Connecting…';
  }

  Future<void> _sendCallMessage(String outcome) async {
    if (_messageSent || !_isCaller) return;
    if (_auth == null || _convos == null) return;

    _messageSent = true;
    try {
      await _convos!.sendMessage(
        _auth!,
        widget.conversationId,
        _callContent(outcome),
        type: app_msg.MessageType.CALL,
      );
    } catch (e) {
      debugPrint('[CallScreen] could not send call message: $e');
    }
  }

  // ── Minimize / System PiP / Expand ───────────────────────────────────────

  Future<void> _syncSystemCallOverlay({bool forceNotification = false}) async {
    if (!SystemPipService.isSupported || _leaving || !mounted) return;
    final hasAnyVideo = _hasAnyVideoNow;
    final callId =
        widget.signalingService.currentCallSessionId ?? widget.conversationId;
    if (_lastSyncedAutoPipVideo != hasAnyVideo || _lastSyncedMuted != _muted) {
      _lastSyncedAutoPipVideo = hasAnyVideo;
      _lastSyncedMuted = _muted;
      if (hasAnyVideo) {
        await SystemPipService.enableForCall(
          numerator: 3,
          denominator: 4,
          isVideo: true,
          muted: _muted,
          title: widget.remoteName,
          callId: callId,
        );
      } else {
        await SystemPipService.disableAutoPip(keepCallActive: true);
      }
    }
    await SystemPipService.updatePipState(
      isVideo: hasAnyVideo,
      muted: _muted,
      title: widget.remoteName,
      status: _connected ? _durationLabel : _statusLabel,
      callId: callId,
    );
    final statusText = _connected ? 'On call' : _statusLabel;
    final statusKey =
        '$_connected|$statusText|${_connectedAtMs ?? 0}|$hasAnyVideo|$_muted';
    if (forceNotification || _lastSyncedOngoingStatus != statusKey) {
      _lastSyncedOngoingStatus = statusKey;
      await SystemPipService.startOrUpdateOngoingCall(
        callId: callId,
        title: widget.remoteName,
        status: statusText,
        connected: _connected,
        startedAtMs: _connectedAtMs,
        isVideo: hasAnyVideo,
        muted: _muted,
      );
    }
  }

  Future<void> _enterSystemPip() async {
    if (!SystemPipService.isSupported || _leaving || !mounted) return;
    if (!_hasAnyVideoNow) return;
    try {
      await SystemPipService.enterPipNow(
        numerator: 3,
        denominator: 4,
        isVideo: true,
        muted: _muted,
        title: widget.remoteName,
      );
    } catch (e) {
      debugPrint('[CallScreen] Manual PiP error: $e');
    }
  }

  void _onPipModeChanged() {
    if (!mounted) return;
    if (!SystemPipService.isInPipMode) {
      if (_minimized) {
        CallOverlayController.expandCall();
      }
      setState(() {
        _minimized = false;
        _showUi = true;
      });
      _scheduleHide();
    } else {
      CallOverlayController.notifyPipUpdated();
    }
  }

  Future<void> _minimizeCall() async {
    if (_minimized || _leaving) return;
    HapticFeedback.lightImpact();
    if (_hasAnyVideoNow && SystemPipService.isSupported) {
      final entered = await SystemPipService.enterPipNow(
        numerator: 3,
        denominator: 4,
        isVideo: true,
        muted: _muted,
        title: widget.remoteName,
      );
      if (entered || !mounted || _leaving) return;
    }
    CallOverlayController.minimizeCall();
    if (mounted) {
      setState(() => _minimized = true);
    }
  }

  void _expandCall() {
    if (!_minimized) return;
    HapticFeedback.selectionClick();
    CallOverlayController.expandCall();
    setState(() {
      _minimized = false;
      _showUi = true;
    });
    _scheduleHide();
  }

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _cameraOff = !widget.isVideo;
    _minimized = CallOverlayController.isMinimized;
    CallOverlayController.minimizedNotifier.addListener(_onOverlayMinimizeChanged);
    CallOverlayController.registerPipCallBuilder(_buildPipCallView);
    SystemPipService.isInPipModeNotifier.addListener(_onPipModeChanged);
    SystemPipService.setHangupHandler(() {
      if (mounted && !_leaving) {
        unawaited(_hangup());
      }
    });
    SystemPipService.setExpandHandler(() {
      if (mounted && !_leaving) {
        _expandCall();
      }
    });
    SystemPipService.setMuteHandler((muted) {
      if (mounted && !_leaving) {
        _applyMuteState(muted ?? !_muted);
      }
    });
    CallKitService.onToggleMuteRequested = (muted) {
      if (mounted && !_leaving) {
        _applyMuteState(muted ?? !_muted);
      }
    };
    CallKitService.onSystemHangupRequested = () {
      if (mounted && !_leaving) {
        unawaited(_hangup());
      }
    };
    try {
      _auth = context.read<AuthProvider>();
      _convos = context.read<ConversationProvider>();
    } catch (e) {
      debugPrint('[CallScreen] Provider lookup skipped in overlay: $e');
    }
    _initCall();
  }

  Future<void> _onRemoteStreamReady(MediaStream stream) async {
    _ringTimer?.cancel();
    unawaited(CallRingtoneService.playConnected());
    if (!mounted) return;
    _connectedAtMs ??= DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _remoteRenderer.srcObject = stream;
      _connected = true;
      _ringing = false;
      _statusOverride = null;
    });
    final callId =
        widget.signalingService.currentCallSessionId ?? widget.conversationId;
    unawaited(CallKitService.markCallConnected(callId));
    unawaited(_syncSystemCallOverlay(forceNotification: true));
    CallOverlayController.notifyPipUpdated();
    try {
      await Helper.setSpeakerphoneOn(_speakerOn);
    } catch (e) {
      debugPrint('[CallScreen] setSpeakerphoneOn error: $e');
    }
    _startTimer();
    _scheduleHide();
  }

  Future<void> _initCall() async {
    unawaited(CallRingtoneService.stop());
    unawaited(_syncSystemCallOverlay(forceNotification: true));

    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    _remoteRenderer.addListener(_onRemoteRendererChanged);
    if (!mounted) return;

    final sig = widget.signalingService;

    _lifecycleSub = sig.onLifecycleChanged.stream.listen((state) {
      if (!mounted) return;
      setState(() {});
    });

    _remoteSub = sig.onRemoteStream.stream.listen(_onRemoteStreamReady);

    _localSub = sig.onLocalStream.stream.listen((stream) {
      if (!mounted) return;
      setState(() => _localRenderer.srcObject = stream);
    });

    _endedSub = sig.onCallEnded.stream.listen((type) async {
      if (_leaving) return;
      _ringTimer?.cancel();
      if (_connected) {
        await CallRingtoneService.playCallEnded();
        await _sendCallMessage(_durationLabel);
        _leave();
      } else {
        if (mounted) {
          setState(() {
            _ringing = false;
            _statusOverride = type == SignalType.callReject
                ? 'Call declined'
                : type == SignalType.callBusy
                    ? 'Line busy'
                    : 'No answer';
          });
        }
        if (type == SignalType.callReject || type == SignalType.callBusy) {
          await CallRingtoneService.playBusy();
        } else {
          await CallRingtoneService.playCallEnded();
        }
        await _sendCallMessage(
          type == SignalType.callReject ? 'REJECTED' : 'MISSED',
        );
        await Future.delayed(const Duration(milliseconds: 1100));
        _leave();
      }
    });

    _busySub = sig.onCallBusy.stream.listen((msg) async {
      if (_leaving) return;
      _ringTimer?.cancel();
      if (msg['type']?.toString().toUpperCase() ==
          'CALL_REJECTED_PERMISSION') {
        await CallRingtoneService.stop();
        _leave();
        return;
      }
      await CallRingtoneService.playBusy();
      if (mounted) {
        setState(() {
          _ringing = false;
          _statusOverride = 'Line busy';
        });
      }
      await _sendCallMessage('MISSED');
      await Future.delayed(const Duration(milliseconds: 1100));
      _leave();
    });

    _calleeRingingConfirmed = PresenceService().isOnline(widget.remoteUserId);
    PresenceService().addListener(_onPresenceChanged);

    _calleeRingingSub = sig.onCalleeRinging.stream.listen((_) {
      if (!mounted || _calleeRingingConfirmed) return;
      setState(() => _calleeRingingConfirmed = true);
      if (_isCaller && _ringing && !_connected && !_leaving) {
        unawaited(CallRingtoneService.playRingback());
      }
    });

    _calleeOfflineSub = sig.onCalleeOffline.stream.listen((reason) async {
      if (_leaving) return;
      _ringTimer?.cancel();
      await CallRingtoneService.playCallEnded();
      if (mounted) {
        setState(() {
          _ringing = false;
          _statusOverride = reason.isNotEmpty ? reason : 'User is offline';
        });
      }
      await _sendCallMessage('MISSED');
      await Future.delayed(const Duration(milliseconds: 1400));
      _leave();
    });

    if (sig.latestLocalStream != null) {
      _localRenderer.srcObject = sig.latestLocalStream;
    }
    if (sig.latestRemoteStream != null) {
      await _onRemoteStreamReady(sig.latestRemoteStream!);
    }

    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(true);
      } catch (e) {
        debugPrint('[CallScreen] setSpeakerphoneOn error: $e');
      }
    }
    if (!mounted) return;

    try {
      if (_isCaller) {
        if (_calleeRingingConfirmed) {
          await CallRingtoneService.playRingback();
        } else {
          await CallRingtoneService.playCalling();
        }
        _ringTimer = Timer(_ringTimeout, _onRingTimeout);

        unawaited(CallKitService.startOutgoingCall(
          callId: sig.currentCallSessionId ?? widget.conversationId,
          callerName: widget.remoteName,
          handle: widget.remoteUserId,
          isVideo: widget.isVideo,
        ));
        await sig.startCall(
          remoteUserId: widget.remoteUserId,
          conversationId: widget.conversationId,
          video: widget.isVideo,
        );
      } else {
        for (int i = 0; i < 30; i++) {
          if (sig.stomp.isConnected) break;
          await Future.delayed(const Duration(milliseconds: 100));
        }

        await sig.answerCall(
          offerMsg: widget.incomingOffer!,
          video: widget.isVideo,
        );
      }
    } catch (e) {
      debugPrint('[CallScreen] call setup failed: $e');
      await CallRingtoneService.playBusy();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: _C.surface,
            content: Row(
              children: [
                Icon(Icons.error_outline_rounded, color: _C.brand, size: 18),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Could not start the call.',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ),
        );
      }
      try {
        await sig.hangup();
      } catch (_) {}
      _leave();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
      CallOverlayController.notifyPipUpdated();
    });
  }

  Future<void> _onRingTimeout() async {
    if (_connected || _leaving) return;
    await CallRingtoneService.playBusy();
    if (mounted) {
      setState(() {
        _ringing = false;
        _statusOverride = 'No answer';
      });
    }
    await Future.delayed(const Duration(milliseconds: 1100));
    await _hangup(outcomeOverride: 'MISSED');
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;

    _timer?.cancel();
    _ringTimer?.cancel();
    _hideTimer?.cancel();

    try {
      _convos?.markCallEnded();
    } catch (_) {}

    CallOverlayController.clearPipCallBuilder();
    CallKitService.onToggleMuteRequested = null;
    CallKitService.onSystemHangupRequested = null;
    unawaited(CallKitService.endAllCalls());
    unawaited(SystemPipService.endCallPip(exitPip: true));
    SystemPipService.setHangupHandler(null);
    SystemPipService.setExpandHandler(null);
    SystemPipService.setMuteHandler(null);

    if (CallOverlayController.isShowing) {
      CallOverlayController.closeCall();
      return;
    }

    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      nav.pushReplacement(
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            onThemeChanged: (_) {},
            currentThemeMode: ThemeMode.system,
          ),
        ),
      );
    }
  }

  Future<void> _hangup({String? outcomeOverride}) async {
    if (_leaving) return;
    _ringTimer?.cancel();

    if (outcomeOverride == null) {
      if (_connected) {
        await CallRingtoneService.playCallEnded();
      } else {
        await CallRingtoneService.stop();
      }
    }

    final outcome =
        outcomeOverride ?? (_connected ? _durationLabel : 'CANCELLED');
    try {
      await widget.signalingService.hangup();
    } catch (e) {
      debugPrint('[CallScreen] hangup error: $e');
    }
    await _sendCallMessage(outcome);
    _leave();
  }

  Future<void> _onBack() async {
    if (_connected) {
      _minimizeCall();
      return;
    }
    _hangup();
  }

  // ── Auto-hiding UI ───────────────────────────────────────────────────────

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_hasActiveVideo) return;
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _hasActiveVideo) {
        setState(() => _showUi = false);
      }
    });
  }

  void _toggleUi() {
    if (!_hasActiveVideo) return;
    setState(() => _showUi = !_showUi);
    if (_showUi) _scheduleHide();
  }

  void _touchUi() {
    HapticFeedback.lightImpact();
    _scheduleHide();
  }

  // ── Controls ─────────────────────────────────────────────────────────────

  void _applyMuteState(bool muted) {
    if (_muted == muted || _leaving || !mounted) return;
    setState(() => _muted = muted);
    widget.signalingService.toggleMute(muted);
    final callId =
        widget.signalingService.currentCallSessionId ?? widget.conversationId;
    unawaited(CallKitService.setSystemMuted(muted, callId: callId));
    unawaited(_syncSystemCallOverlay(forceNotification: true));
    CallOverlayController.notifyPipUpdated();
  }

  void _toggleMute() {
    _touchUi();
    _applyMuteState(!_muted);
  }

  Future<void> _toggleCamera() async {
    _touchUi();
    final nextCameraOff = !_cameraOff;

    final hasVideoTrack =
    (_localRenderer.srcObject?.getVideoTracks().isNotEmpty ?? false);

    if (!nextCameraOff && !hasVideoTrack) {
      try {
        await widget.signalingService.enableVideo();
      } catch (e) {
        debugPrint('[CallScreen] enableVideo error: $e');
        return;
      }
    } else {
      widget.signalingService.toggleCamera(nextCameraOff);
    }

    if (!mounted) return;
    setState(() {
      _cameraOff = nextCameraOff;
      if (nextCameraOff) _showUi = true;
    });
    unawaited(_syncSystemCallOverlay());
    if (!nextCameraOff) _scheduleHide();
  }

  Future<void> _toggleSpeaker() async {
    HapticFeedback.lightImpact();
    final next = !_speakerOn;
    try {
      await Helper.setSpeakerphoneOn(next);
    } catch (_) {}
    if (mounted) setState(() => _speakerOn = next);
  }

  void _switchCamera() {
    _touchUi();
    widget.signalingService.switchCamera();
  }

  void _onPresenceChanged() {
    if (!mounted) return;
    if (PresenceService().isOnline(widget.remoteUserId) &&
        !_calleeRingingConfirmed) {
      setState(() => _calleeRingingConfirmed = true);
      unawaited(_syncSystemCallOverlay());
      if (_isCaller && _ringing && !_connected && !_leaving) {
        unawaited(CallRingtoneService.playRingback());
        unawaited(widget.signalingService.resendOfferForOnlineCallee());
      }
    }
  }

  void _onRemoteRendererChanged() {
    if (!mounted) return;
    setState(() {});
    unawaited(_syncSystemCallOverlay());
    CallOverlayController.notifyPipUpdated();
  }

  @override
  void dispose() {
    _remoteRenderer.removeListener(_onRemoteRendererChanged);
    PresenceService().removeListener(_onPresenceChanged);
    _calleeRingingSub?.cancel();
    _calleeOfflineSub?.cancel();
    _timer?.cancel();
    _ringTimer?.cancel();
    _hideTimer?.cancel();
    _remoteSub?.cancel();
    _localSub?.cancel();
    _endedSub?.cancel();
    _busySub?.cancel();
    _lifecycleSub?.cancel();
    CallOverlayController.minimizedNotifier
        .removeListener(_onOverlayMinimizeChanged);
    SystemPipService.isInPipModeNotifier.removeListener(_onPipModeChanged);
    CallOverlayController.clearPipCallBuilder();
    CallKitService.onToggleMuteRequested = null;
    CallKitService.onSystemHangupRequested = null;
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    CallRingtoneService.stop();
    CallKitService.endAllCalls();
    unawaited(SystemPipService.endCallPip(exitPip: true));
    SystemPipService.setHangupHandler(null);
    SystemPipService.setExpandHandler(null);
    SystemPipService.setMuteHandler(null);
    Helper.setSpeakerphoneOn(false).catchError((_) {});
    super.dispose();
  }

  // ── Build ────────────────────────────────────────────────────────────────

  String? get _remoteAvatarUrl {
    final offerAvatar = widget.incomingOffer?['avatar']?.toString();
    if (offerAvatar != null && offerAvatar.trim().isNotEmpty) {
      return offerAvatar.trim();
    }
    final convos = _convos?.conversations;
    if (convos != null) {
      final currentConv =
          convos.where((c) => c.id == widget.conversationId).firstOrNull;
      final member = currentConv?.members
          .where((m) => m.userId == widget.remoteUserId)
          .firstOrNull;
      if (member?.profileImageUrl != null &&
          member!.profileImageUrl!.isNotEmpty) {
        return member.profileImageUrl;
      }
      for (final c in convos) {
        final m =
            c.members.where((m) => m.userId == widget.remoteUserId).firstOrNull;
        if (m?.profileImageUrl != null && m!.profileImageUrl!.isNotEmpty) {
          return m.profileImageUrl;
        }
      }
    }
    return null;
  }

  Widget _buildPipCallView(BuildContext context) {
    final remoteAvatarUrl = _remoteAvatarUrl;
    final initials = _initials(widget.remoteName);
    final hasRemoteVideo = _hasRemoteVideo && _remoteRenderer.srcObject != null;
    final hasLocalVideo = _hasLocalVideo && _localRenderer.srcObject != null;

    final Widget bg = hasRemoteVideo
        ? Container(
            color: _C.bg,
            child: RTCVideoView(
              _remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          )
        : LayoutBuilder(
            builder: (context, c) {
              final avatarRadius = (c.maxHeight * 0.22).clamp(18.0, 32.0);
              return Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.2),
                    radius: 1.1,
                    colors: [
                      _C.brand.withValues(alpha: 0.28),
                      _C.pipCard,
                    ],
                  ),
                ),
                child: Center(
                  child: CircleAvatar(
                    radius: avatarRadius,
                    backgroundColor: const Color(0xFF569CD6),
                    child: (remoteAvatarUrl != null &&
                            remoteAvatarUrl.trim().isNotEmpty)
                        ? ClipOval(
                            child: Image.network(
                              remoteAvatarUrl.trim(),
                              width: avatarRadius * 2,
                              height: avatarRadius * 2,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Text(
                                initials,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: avatarRadius * 0.72,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                        : Text(
                            initials,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: avatarRadius * 0.72,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              );
            },
          );

    return PiPCallView(
      title: widget.remoteName,
      statusLabel: _statusLabel,
      muted: _muted,
      background: bg,
      hasLocalVideo: hasLocalVideo,
      localRenderer: _localRenderer,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Voice-only calls minimize cleanly behind OS status-bar/Dynamic Island pill
    // with zero in-app floating overlay card. Video calls enter OS PiP via RootPipCallHost.
    if (_minimized) {
      return const SizedBox.shrink();
    }

    final liveVideo = _hasActiveVideo;
    final pad = MediaQuery.of(context).padding;
    final uiVisible = _showUi || !liveVideo;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        backgroundColor: _C.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _Backdrop(),

            // Stage
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleUi,
                child: _buildStage(pad.top + 84, pad.bottom + 160),
              ),
            ),

            // Bottom scrim
            if (liveVideo)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: _AutoHide(
                    visible: uiVisible,
                    hiddenOffset: Offset.zero,
                    child: Container(
                      height: 240,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.75),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Top Header (Works for BOTH Voice & Video)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _AutoHide(
                visible: uiVisible,
                hiddenOffset: const Offset(0, -0.4),
                child: _CallHeader(
                  name: widget.remoteName,
                  status: _statusLabel,
                  muted: _muted,
                  showTitle: liveVideo,
                  onMinimize: _minimizeCall,
                  onSystemPip: liveVideo ? _enterSystemPip : null,
                ),
              ),
            ),

            // Bottom Controls
            Positioned(
              left: 0,
              right: 0,
              bottom: pad.bottom + 24,
              child: _AutoHide(
                visible: uiVisible,
                hiddenOffset: const Offset(0, 0.4),
                child: Center(
                  child: _ControlBar(
                    muted: _muted,
                    cameraOff: _cameraOff,
                    speakerOn: _speakerOn,
                    onMute: _toggleMute,
                    onSpeaker: _toggleSpeaker,
                    onCameraToggle: _toggleCamera,
                    onSwitchCamera: _switchCamera,
                    onHangup: () {
                      HapticFeedback.mediumImpact();
                      _hangup();
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  RTCVideoViewObjectFit _smartVideoFit(
    BuildContext context,
    RTCVideoRenderer renderer,
  ) {
    final size = MediaQuery.sizeOf(context);
    if (size.shortestSide >= 600 || size.width > size.height) {
      return RTCVideoViewObjectFit.RTCVideoViewObjectFitContain;
    }
    final vw = renderer.value.width;
    final vh = renderer.value.height;
    if (vw > 0 && vh > 0) {
      final isVideoLandscape = vw > vh;
      final isScreenLandscape = size.width > size.height;
      if (isVideoLandscape != isScreenLandscape) {
        return RTCVideoViewObjectFit.RTCVideoViewObjectFitContain;
      }
    }
    return RTCVideoViewObjectFit.RTCVideoViewObjectFitCover;
  }

  Widget _buildStage(double topInset, double bottomInset) {
    if (_hasActiveVideo) {
      return _PipStage(
        topInset: topInset,
        bottomInset: bottomInset,
        remote: _hasRemoteVideo
            ? Container(
                color: _C.bg,
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: _smartVideoFit(context, _remoteRenderer),
                ),
              )
            : _RemoteCameraOffPlaceholder(
                name: widget.remoteName,
                avatarUrl: _remoteAvatarUrl,
              ),
        local: _cameraOff
            ? const _CameraOffPlaceholder()
            : Container(
                color: _C.bg,
                child: RTCVideoView(
                  _localRenderer,
                  mirror: true,
                  objectFit: _smartVideoFit(context, _localRenderer),
                ),
              ),
      );
    }

    final showPreview = !_cameraOff && _localRenderer.srcObject != null;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (showPreview) ...[
          Container(
            color: _C.bg,
            child: RTCVideoView(
              _localRenderer,
              mirror: true,
              objectFit: _smartVideoFit(context, _localRenderer),
            ),
          ),
          Container(color: Colors.black.withValues(alpha: 0.55)),
        ],
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 110),
            child: _CallerInfo(
              name: widget.remoteName,
              avatarUrl: _remoteAvatarUrl,
              status: _statusLabel,
              connected: _connected,
              waiting: !_connected,
              muted: _muted,
            ),
          ),
        ),
        // Keep an attached DOM <video> renderer on Web/iOS PWA during audio-only
        // calls so WebKit plays remote audio tracks reliably.
        if (kIsWeb && _remoteRenderer.srcObject != null)
          Positioned(
            width: 1,
            height: 1,
            child: Opacity(
              opacity: 0.01,
              child: RTCVideoView(_remoteRenderer),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Backdrop / animation helpers
// ─────────────────────────────────────────────────────────────────────────────

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.45),
          radius: 1.35,
          colors: [_C.brand.withValues(alpha: 0.34), _C.bg],
        ),
      ),
    );
  }
}

class _AutoHide extends StatelessWidget {
  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  const _AutoHide({
    required this.visible,
    required this.hiddenOffset,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        offset: visible ? Offset.zero : hiddenOffset,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 250),
          opacity: visible ? 1 : 0,
          child: child,
        ),
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  final Color color;
  const _PulseDot({required this.color});

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_c),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Caller info (ringing / connecting / audio call)
// ─────────────────────────────────────────────────────────────────────────────

class _CallerInfo extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final String status;
  final bool connected;
  final bool waiting;
  final bool muted;

  const _CallerInfo({
    required this.name,
    this.avatarUrl,
    required this.status,
    required this.connected,
    required this.waiting,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RippleAvatar(
            name: name,
            avatarUrl: avatarUrl,
            rippling: waiting,
            size: 132,
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 28,
                color: Colors.white,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (connected) ...[
                const Icon(
                  Icons.signal_cellular_alt_rounded,
                  color: Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                status,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: muted
                ? Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.mic_off_rounded,
                        color: _C.brand, size: 15),
                    const SizedBox(width: 6),
                    const Text('Microphone off',
                        style: TextStyle(
                            color: Colors.white, fontSize: 12)),
                  ],
                ),
              ),
            )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _RippleAvatar extends StatefulWidget {
  final String name;
  final String? avatarUrl;
  final bool rippling;
  final double size;

  const _RippleAvatar({
    required this.name,
    this.avatarUrl,
    required this.rippling,
    required this.size,
  });

  @override
  State<_RippleAvatar> createState() => _RippleAvatarState();
}

class _RippleAvatarState extends State<_RippleAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.rippling) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _RippleAvatar old) {
    super.didUpdateWidget(old);
    if (widget.rippling && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.rippling && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final box = size * 1.6;

    return SizedBox(
      width: box,
      height: box,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.rippling)
                for (var i = 0; i < 3; i++) _ring((_c.value + i / 3) % 1.0),
              Container(
                width: size + 22,
                height: size + 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
              CircleAvatar(
                radius: size / 2,
                backgroundColor: _C.brand,
                child: (widget.avatarUrl != null &&
                        widget.avatarUrl!.trim().isNotEmpty)
                    ? ClipOval(
                        child: Image.network(
                          widget.avatarUrl!.trim(),
                          width: size,
                          height: size,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Text(
                            _initials(widget.name),
                            style: TextStyle(
                              fontSize: size * 0.36,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        _initials(widget.name),
                        style: TextStyle(
                          fontSize: size * 0.36,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _ring(double t) {
    final scale = 1.0 + t * 0.65;
    return Opacity(
      opacity: (1 - t) * 0.35,
      child: Container(
        width: (widget.size + 14) * scale,
        height: (widget.size + 14) * scale,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _C.brand,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header (Diagonal Minimize Icon + Video Title)
// ─────────────────────────────────────────────────────────────────────────────

class _CallHeader extends StatelessWidget {
  final String name;
  final String status;
  final bool muted;
  final bool showTitle;
  final VoidCallback onMinimize;
  final VoidCallback? onSystemPip;

  const _CallHeader({
    required this.name,
    required this.status,
    required this.muted,
    required this.showTitle,
    required this.onMinimize,
    this.onSystemPip,
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;

    return Container(
      padding: EdgeInsets.fromLTRB(12, top + 8, 16, 24),
      decoration: showTitle
          ? BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.7),
            Colors.transparent,
          ],
        ),
      )
          : null,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Minimize Call',
            onPressed: onMinimize,
            icon: const Icon(
              Icons.close_fullscreen_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          if (showTitle) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const _PulseDot(color: _C.online),
                      const SizedBox(width: 6),
                      Text(
                        status,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else
            const Spacer(),

          if (onSystemPip != null)
            IconButton(
              tooltip: 'Pop out Picture-in-Picture',
              onPressed: onSystemPip,
              icon: Icon(
                Icons.picture_in_picture_alt_rounded,
                color: Colors.white.withValues(alpha: 0.85),
                size: 22,
              ),
            ),

          if (muted && showTitle)
            Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.mic_off_rounded, color: _C.brand, size: 18),
            ),
        ],
      ),
    );
  }
}

class _CameraOffPlaceholder extends StatelessWidget {
  const _CameraOffPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _C.surface,
      alignment: Alignment.center,
      child: const Icon(Icons.videocam_off_rounded,
          color: Colors.white54, size: 28),
    );
  }
}

class _RemoteCameraOffPlaceholder extends StatelessWidget {
  final String name;
  final String? avatarUrl;

  const _RemoteCameraOffPlaceholder({
    required this.name,
    this.avatarUrl,
  });

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl?.trim() ?? '';
    final initial = _initials(name);

    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 180;
        final radius = compact ? 24.0 : 48.0;
        final fallback = Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: radius * 0.72,
            fontWeight: FontWeight.w600,
          ),
        );

        return Container(
          color: _C.surface,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: radius,
                backgroundColor: _C.brand,
                child: url.isNotEmpty
                    ? ClipOval(
                        child: Image.network(
                          url,
                          width: radius * 2,
                          height: radius * 2,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => fallback,
                        ),
                      )
                    : fallback,
              ),
              if (!compact) ...[
                const SizedBox(height: 12),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Camera off',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PipStage extends StatefulWidget {
  final double topInset;
  final double bottomInset;
  final Widget remote;
  final Widget local;

  const _PipStage({
    required this.topInset,
    required this.bottomInset,
    required this.remote,
    required this.local,
  });

  @override
  State<_PipStage> createState() => _PipStageState();
}

class _PipStageState extends State<_PipStage> {
  static const double _w = 108;
  static const double _h = 152;
  static const double _margin = 12;

  bool _swapped = false;
  bool _right = true;
  bool _bottom = false;
  Offset? _drag;

  @override
  Widget build(BuildContext context) {
    final main = _swapped ? widget.local : widget.remote;
    final pip = _swapped ? widget.remote : widget.local;

    return LayoutBuilder(
      builder: (context, c) {
        final minX = _margin;
        final maxX = math.max(minX, c.maxWidth - _w - _margin);
        final minY = widget.topInset;
        final maxY = math.max(minY, c.maxHeight - _h - widget.bottomInset);

        final snapped = Offset(_right ? maxX : minX, _bottom ? maxY : minY);
        final pos = _drag ?? snapped;
        final dragging = _drag != null;

        return Stack(
          children: [
            Positioned.fill(child: main),
            AnimatedPositioned(
              duration:
              dragging ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              width: _w,
              height: _h,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _swapped = !_swapped);
                },
                onPanStart: (_) => setState(() => _drag = snapped),
                onPanUpdate: (d) {
                  final cur = _drag ?? snapped;
                  setState(() {
                    _drag = Offset(
                      (cur.dx + d.delta.dx).clamp(minX, maxX).toDouble(),
                      (cur.dy + d.delta.dy).clamp(minY, maxY).toDouble(),
                    );
                  });
                },
                onPanEnd: (_) {
                  final p = _drag ?? snapped;
                  setState(() {
                    _right = p.dx + _w / 2 > c.maxWidth / 2;
                    _bottom = p.dy + _h / 2 > (minY + maxY + _h) / 2;
                    _drag = null;
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _C.brand, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: pip,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Control bar (Speaker, Start Video, Mute, End Call)
// ─────────────────────────────────────────────────────────────────────────────

class _ControlBar extends StatelessWidget {
  final bool muted;
  final bool cameraOff;
  final bool speakerOn;
  final VoidCallback onMute;
  final VoidCallback onSpeaker;
  final VoidCallback onCameraToggle;
  final VoidCallback onSwitchCamera;
  final VoidCallback onHangup;

  const _ControlBar({
    required this.muted,
    required this.cameraOff,
    required this.speakerOn,
    required this.onMute,
    required this.onSpeaker,
    required this.onCameraToggle,
    required this.onSwitchCamera,
    required this.onHangup,
  });

  @override
  Widget build(BuildContext context) {
    final buttons = <Widget>[
      _ControlButton(
        icon: speakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded,
        label: 'Speaker',
        active: speakerOn,
        onTap: onSpeaker,
      ),
      _ControlButton(
        icon: cameraOff ? Icons.videocam_off_rounded : Icons.videocam_rounded,
        label: cameraOff ? 'Start Video' : 'Stop Video',
        active: !cameraOff,
        onTap: onCameraToggle,
      ),
      if (!cameraOff)
        _ControlButton(
          icon: Icons.flip_camera_ios_rounded,
          label: 'Flip',
          onTap: onSwitchCamera,
        ),
      _ControlButton(
        icon: muted ? Icons.mic_off_rounded : Icons.mic_rounded,
        label: muted ? 'Unmute' : 'Mute',
        active: muted,
        onTap: onMute,
      ),
      _ControlButton(
        icon: Icons.call_end_rounded,
        label: 'End Call',
        danger: true,
        onTap: onHangup,
      ),
    ];

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: buttons,
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;
  final double size;

  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
    this.size = 60,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = danger
        ? _C.danger
        : active
        ? Colors.white
        : Colors.white.withValues(alpha: 0.22);
    final Color fg = (active && !danger) ? _C.bg : Colors.white;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 66,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                boxShadow: danger
                    ? [
                  BoxShadow(
                    color: _C.danger.withValues(alpha: 0.45),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ]
                    : null,
              ),
              child: Icon(icon, color: fg, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}