import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Flutter call screens with native Android Picture-in-Picture state.
///
/// Ensures:
/// 1. Auto-PiP is enabled ONLY while an active call is on screen.
/// 2. When a call ends, auto-PiP is disabled so normal app navigation never
///    shrinks the app into PiP.
/// 3. If the call ends while the activity is currently in System PiP, the
///    activity is brought back to full-screen automatically.
class SystemPipService {
  SystemPipService._();

  static const _channel = MethodChannel('com.example.love_in_chat/pip');

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  static Future<void> enableForCall({
    int numerator = 3,
    int denominator = 4,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('enableCallPip', {
        'numerator': numerator,
        'denominator': denominator,
      });
    } catch (e) {
      debugPrint('[SystemPip] enableForCall error: $e');
    }
  }

  static Future<bool> enterPipNow({
    int numerator = 3,
    int denominator = 4,
  }) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('enterPipNow', {
        'numerator': numerator,
        'denominator': denominator,
      });
      return ok ?? false;
    } catch (e) {
      debugPrint('[SystemPip] enterPipNow error: $e');
      return false;
    }
  }

  static Future<void> endCallPip({bool exitPip = true}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('endCallPip', {
        'exitPip': exitPip,
      });
    } catch (e) {
      debugPrint('[SystemPip] endCallPip error: $e');
    }
  }
}
