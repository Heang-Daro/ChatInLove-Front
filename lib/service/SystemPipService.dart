import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Flutter call screens with native OS Picture-in-Picture and ongoing
/// CallKit / Telecom state on Android and iOS.
///
/// Ensures:
/// 1. Auto-PiP is enabled ONLY while an active video call exists.
/// 2. Voice-only calls and idle app navigation never shrink the app into PiP.
/// 3. Native PiP mode changes (`onPipModeChanged`), mute toggles, and hangup
///    actions propagate synchronously between native and Flutter.
class SystemPipService {
  SystemPipService._();

  static const _channel = MethodChannel('com.example.love_in_chat/pip');

  /// Emits `true` when the OS window is actively shrunk into system PiP.
  static final ValueNotifier<bool> isInPipModeNotifier = ValueNotifier(false);
  static bool get isInPipMode => isInPipModeNotifier.value;

  static VoidCallback? _hangupHandler;
  static VoidCallback? _expandHandler;
  static ValueChanged<bool?>? _muteHandler;
  static bool _handlerBound = false;

  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static void setHangupHandler(VoidCallback? handler) {
    _hangupHandler = handler;
    _ensureChannelHandler();
  }

  static void setExpandHandler(VoidCallback? handler) {
    _expandHandler = handler;
    _ensureChannelHandler();
  }

  static void setMuteHandler(ValueChanged<bool?>? handler) {
    _muteHandler = handler;
    _ensureChannelHandler();
  }

  static void setPipModeForTesting(bool inPip) {
    if (isInPipModeNotifier.value != inPip) {
      isInPipModeNotifier.value = inPip;
    }
  }

  static void _ensureChannelHandler() {
    if (!isSupported || _handlerBound) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'hangupFromNotification':
          _hangupHandler?.call();
          break;
        case 'expandCallFromNotification':
          _expandHandler?.call();
          break;
        case 'toggleMuteFromPip':
          final muted = call.arguments is bool ? call.arguments as bool : null;
          _muteHandler?.call(muted);
          break;
        case 'onPipModeChanged':
          final next = call.arguments == true;
          if (isInPipModeNotifier.value != next) {
            isInPipModeNotifier.value = next;
          }
          break;
      }
    });
  }

  static Future<void> enableForCall({
    int numerator = 3,
    int denominator = 4,
    bool isVideo = true,
    bool muted = false,
    String? title,
    String? callId,
  }) async {
    if (!isSupported) return;
    _ensureChannelHandler();
    try {
      await _channel.invokeMethod('enableCallPip', {
        'numerator': numerator,
        'denominator': denominator,
        'isVideo': isVideo,
        'muted': muted,
        'title': ?title,
        'callId': ?callId,
      });
    } catch (e) {
      debugPrint('[SystemPip] enableForCall error: $e');
    }
  }

  static Future<void> updatePipState({
    bool? isVideo,
    bool? muted,
    int? numerator,
    int? denominator,
    String? title,
    String? status,
    String? callId,
  }) async {
    if (!isSupported) return;
    _ensureChannelHandler();
    try {
      await _channel.invokeMethod('updatePipState', {
        'isVideo': ?isVideo,
        'muted': ?muted,
        'numerator': ?numerator,
        'denominator': ?denominator,
        'title': ?title,
        'status': ?status,
        'callId': ?callId,
      });
    } catch (e) {
      debugPrint('[SystemPip] updatePipState error: $e');
    }
  }

  static Future<void> disableAutoPip({bool keepCallActive = false}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('disableAutoPip', {
        'keepCallActive': keepCallActive,
      });
    } catch (e) {
      debugPrint('[SystemPip] disableAutoPip error: $e');
    }
  }

  static Future<void> startOrUpdateOngoingCall({
    String? callId,
    required String title,
    required String status,
    required bool connected,
    int? startedAtMs,
    bool isVideo = false,
    bool muted = false,
  }) async {
    if (!isSupported) return;
    _ensureChannelHandler();
    try {
      await _channel.invokeMethod('startOngoingCall', {
        'callId': ?callId,
        'title': title,
        'status': status,
        'connected': connected,
        'startedAtMs': ?startedAtMs,
        'isVideo': isVideo,
        'muted': muted,
      });
    } catch (e) {
      debugPrint('[SystemPip] startOrUpdateOngoingCall error: $e');
    }
  }

  static Future<void> stopOngoingCall() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('stopOngoingCall');
    } catch (e) {
      debugPrint('[SystemPip] stopOngoingCall error: $e');
    }
  }

  static Future<bool> enterPipNow({
    int numerator = 3,
    int denominator = 4,
    bool isVideo = true,
    bool muted = false,
    String? title,
  }) async {
    if (!isSupported || !isVideo) return false;
    _ensureChannelHandler();
    try {
      final ok = await _channel.invokeMethod<bool>('enterPipNow', {
        'numerator': numerator,
        'denominator': denominator,
        'isVideo': isVideo,
        'muted': muted,
        'title': ?title,
      });
      return ok ?? false;
    } catch (e) {
      debugPrint('[SystemPip] enterPipNow error: $e');
      return false;
    }
  }

  static Future<void> endCallPip({bool exitPip = true}) async {
    if (isInPipModeNotifier.value) {
      isInPipModeNotifier.value = false;
    }
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('endCallPip', {
        'exitPip': exitPip,
      });
    } catch (e) {
      debugPrint('[SystemPip] endCallPip error: $e');
    }
  }
}
