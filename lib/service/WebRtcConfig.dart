import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Shared ICE configuration for 1-to-1 and group WebRTC calls.
///
/// STUN only discovers a peer's public address. When both devices are on the
/// same Wi-Fi the host candidates connect directly, but across different
/// networks (mobile data, strict NAT, carrier-grade NAT) a TURN relay is
/// required. Without TURN the peer connection can reach "connected" while no
/// audio/video ever flows.
///
/// Two ways to supply TURN, both at build time (never commit credentials):
///
/// 1. A credentials endpoint that returns an `iceServers` array. This is what
///    the free Metered Open Relay plan gives you:
///
///    ```bash
///    flutter build web --release \
///      --dart-define=TURN_CREDENTIALS_URL="https://your-app.metered.live/api/v1/turn/credentials?apiKey=YOUR_KEY"
///    ```
///
/// 2. Static long-term credentials:
///
///    ```bash
///    flutter build web --release \
///      --dart-define=TURN_URL="turn:turn.example.com:3478,turns:turn.example.com:5349?transport=tcp" \
///      --dart-define=TURN_USERNAME=myuser \
///      --dart-define=TURN_CREDENTIAL=mypassword
///    ```
///
/// Multiple URLs can be comma-separated. Both `turn:` (UDP/TCP) and
/// `turns:` (TLS) entries are supported.
class WebRtcConfig {
  WebRtcConfig._();

  static const String _turnUrls =
      String.fromEnvironment('TURN_URL', defaultValue: '');
  static const String _turnUsername =
      String.fromEnvironment('TURN_USERNAME', defaultValue: '');
  static const String _turnCredential =
      String.fromEnvironment('TURN_CREDENTIAL', defaultValue: '');
  static const String _turnCredentialsUrl =
      String.fromEnvironment('TURN_CREDENTIALS_URL', defaultValue: '');

  /// Credentials returned by [TURN_CREDENTIALS_URL] are time limited, so the
  /// resolved list is cached for a short while instead of re-fetching it for
  /// every participant of a group call.
  static const Duration _cacheTtl = Duration(minutes: 30);
  static List<Map<String, dynamic>>? _cachedIceServers;
  static DateTime? _cachedAt;

  static const List<Map<String, dynamic>> _stunServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    {'urls': 'stun:stun2.l.google.com:19302'},
  ];

  /// True when static TURN URLs were provided at build time.
  static bool get hasStaticTurn => _turnUrls.trim().isNotEmpty;

  /// True when a TURN credentials endpoint was provided at build time.
  static bool get hasCredentialsUrl => _turnCredentialsUrl.trim().isNotEmpty;

  /// True when the app was built with any TURN source.
  static bool get hasTurn => hasStaticTurn || hasCredentialsUrl;

  static List<Map<String, dynamic>> _staticTurnServers() {
    if (!hasStaticTurn) return const [];
    final urls = _turnUrls
        .split(',')
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty);

    return [
      for (final url in urls)
        {
          'urls': url,
          if (_turnUsername.isNotEmpty) 'username': _turnUsername,
          if (_turnCredential.isNotEmpty) 'credential': _turnCredential,
        },
    ];
  }

  /// Resolves the ICE server list, fetching TURN credentials when configured.
  ///
  /// Always returns STUN servers, so a failing/absent TURN endpoint degrades to
  /// same-network calls instead of throwing.
  static Future<List<Map<String, dynamic>>> resolveIceServers() async {
    final cached = _cachedIceServers;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }

    final servers = <Map<String, dynamic>>[..._stunServers];

    if (hasCredentialsUrl) {
      try {
        final response = await http
            .get(Uri.parse(_turnCredentialsUrl.trim()))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = json.decode(response.body);
          final rawList = decoded is List
              ? decoded
              : (decoded is Map ? decoded['iceServers'] : null);
          if (rawList is List) {
            for (final entry in rawList) {
              if (entry is! Map) continue;
              final urls = entry['urls'];
              if (urls == null) continue;
              servers.add({
                'urls': urls is List
                    ? urls.map((url) => url.toString()).toList()
                    : urls.toString(),
                if (entry['username'] != null)
                  'username': entry['username'].toString(),
                if (entry['credential'] != null)
                  'credential': entry['credential'].toString(),
              });
            }
            debugPrint('[WebRTC] Loaded ${servers.length - _stunServers.length} '
                'TURN server(s) from the credentials endpoint.');
          } else {
            debugPrint('[WebRTC] TURN credentials endpoint returned an '
                'unexpected payload.');
          }
        } else {
          debugPrint('[WebRTC] TURN credentials endpoint returned '
              'HTTP ${response.statusCode}.');
        }
      } catch (_) {
        debugPrint('[WebRTC] Could not load TURN credentials; using fallback.');
      }
    }

    servers.addAll(_staticTurnServers());

    _cachedIceServers = servers;
    _cachedAt = DateTime.now();
    return servers;
  }

  /// ICE servers to give to `createPeerConnection` when no async loading is
  /// possible. Prefer [resolveIceServers] inside call setup.
  static List<Map<String, dynamic>> get iceServers => [
        ..._stunServers,
        ..._staticTurnServers(),
      ];

  /// Full RTCConfiguration map for `createPeerConnection` (static only).
  static Map<String, dynamic> get peerConnectionConfig => {
        'iceServers': iceServers,
      };

  /// Logs a clear warning when a call is made without any TURN relay, because
  /// cross-network calls will connect without audio/video.
  static void warnIfNoTurn() {
    if (!hasTurn) {
      debugPrint(
        '[WebRTC] No TURN server configured. Calls between different '
        'networks (mobile data / strict NAT) will not carry audio or video. '
        'Build with --dart-define=TURN_CREDENTIALS_URL (Metered Open Relay) or '
        '--dart-define=TURN_URL / TURN_USERNAME / TURN_CREDENTIAL.',
      );
    }
  }
}
