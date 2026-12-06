import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../api/api.dart';

/// Manages continuous live-location updates.
///
/// On Android, delegates to [LiveLocationForegroundService] so GPS tracking
/// continues reliably even when the screen is locked or the app is minimized,
/// sending `PATCH /api/conversations/{conversationId}/live-locations/{sessionId}`
/// directly and supporting the notification "Stop" button.
///
/// On non-Android platforms, falls back to a [Geolocator.getPositionStream]
/// while the app remains running.
class LiveLocationBackgroundService {
  LiveLocationBackgroundService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.love_in_chat/live_location',
  );

  static StreamSubscription<Position>? _fallbackSub;
  static Timer? _expiryTimer;
  static String? _activeSessionId;

  static String? get activeSessionId => _activeSessionId;

  static Future<void> start({
    required String accessToken,
    required String conversationId,
    required String sessionId,
    required DateTime expiresAt,
    required String chatTitle,
    void Function(Position position)? onFallbackPosition,
    VoidCallback? onExpired,
  }) async {
    await stop();
    _activeSessionId = sessionId;

    final expiresAtMs = expiresAt.millisecondsSinceEpoch;
    final remaining = expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      await stop();
      onExpired?.call();
      return;
    }

    _expiryTimer = Timer(remaining, () {
      unawaited(stop());
      onExpired?.call();
    });

    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('startLiveLocation', {
          'restUrl': REST_URL,
          'accessToken': accessToken,
          'conversationId': conversationId,
          'sessionId': sessionId,
          'expiresAtMs': expiresAtMs,
          'chatTitle': chatTitle,
        });
        return;
      } catch (e) {
        debugPrint('LiveLocationBackgroundService start error: $e');
      }
    }

    // Fallback stream for iOS / desktop / if native channel unavailable.
    try {
      _fallbackSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
        ),
      ).listen((position) {
        if (_activeSessionId != sessionId) return;
        onFallbackPosition?.call(position);
      });
    } catch (e) {
      debugPrint('LiveLocation fallback stream error: $e');
    }
  }

  static Future<void> updateAuthToken(String accessToken) async {
    if (kIsWeb || !Platform.isAndroid || _activeSessionId == null) return;
    try {
      await _channel.invokeMethod('updateToken', {'accessToken': accessToken});
    } catch (_) {}
  }

  static Future<void> stop() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    await _fallbackSub?.cancel();
    _fallbackSub = null;
    _activeSessionId = null;

    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('stopLiveLocation');
      } catch (e) {
        debugPrint('LiveLocationBackgroundService stop error: $e');
      }
    }
  }
}
