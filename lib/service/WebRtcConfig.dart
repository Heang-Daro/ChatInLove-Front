import 'package:flutter/foundation.dart';

/// Shared ICE configuration for 1-to-1 and group WebRTC calls.
///
/// STUN only discovers a peer's public address. When both devices are on the
/// same Wi-Fi the host candidates connect directly, but across different
/// networks (mobile data, strict NAT, carrier-grade NAT) a TURN relay is
/// required. Without TURN the peer connection can reach "connected" while no
/// audio/video ever flows.
///
/// Supply TURN credentials at build time (never commit real credentials):
///
/// ```bash
/// flutter build web --release \
///   --dart-define=TURN_URL="turn:turn.example.com:3478,turns:turn.example.com:5349?transport=tcp" \
///   --dart-define=TURN_USERNAME=myuser \
///   --dart-define=TURN_CREDENTIAL=mypassword
/// ```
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

  static const List<Map<String, String>> _stunServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
    {'urls': 'stun:stun2.l.google.com:19302'},
  ];

  /// True when at least one TURN URL was provided at build time.
  static bool get hasTurn => _turnUrls.trim().isNotEmpty;

  /// ICE servers to give to `createPeerConnection`.
  static List<Map<String, String>> get iceServers {
    final servers = <Map<String, String>>[..._stunServers];
    if (!hasTurn) return servers;

    final urls = _turnUrls
        .split(',')
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty);

    for (final url in urls) {
      servers.add({
        'urls': url,
        if (_turnUsername.isNotEmpty) 'username': _turnUsername,
        if (_turnCredential.isNotEmpty) 'credential': _turnCredential,
      });
    }
    return servers;
  }

  /// Full RTCConfiguration map for `createPeerConnection`.
  static Map<String, dynamic> get peerConnectionConfig => {
        'iceServers': iceServers,
      };

  /// Logs a clear warning when a call is made without a TURN relay, because
  /// cross-network calls will connect without audio/video.
  static void warnIfNoTurn() {
    if (!hasTurn) {
      debugPrint(
        '[WebRTC] No TURN server configured. Calls between different '
        'networks (mobile data / strict NAT) will not carry audio or video. '
        'Build with --dart-define=TURN_URL, TURN_USERNAME and TURN_CREDENTIAL.',
      );
    }
  }
}
