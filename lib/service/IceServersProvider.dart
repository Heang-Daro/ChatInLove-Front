import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api/api.dart';
import 'WebRtcConfig.dart';

typedef IceServerAuthorizedRequest =
    Future<http.Response> Function(
      Future<http.Response> Function(String token) sendRequest,
    );

typedef IceServerHttpGet =
    Future<http.Response> Function(Uri uri, Map<String, String> headers);

class IceServersConfiguration {
  final List<Map<String, dynamic>> iceServers;
  final bool relayAvailable;

  const IceServersConfiguration({
    required this.iceServers,
    required this.relayAvailable,
  });
}

class IceServersProvider {
  static const Duration _cacheTtl = Duration(hours: 6);
  static const Duration _requestTimeout = Duration(seconds: 8);

  final IceServerHttpGet _httpGet;
  IceServerAuthorizedRequest? _authorizedRequest;
  IceServersConfiguration? _cachedConfiguration;
  DateTime? _cachedAt;
  Future<IceServersConfiguration>? _loading;
  int _authorizationGeneration = 0;

  IceServersProvider({
    IceServerAuthorizedRequest? authorizedRequest,
    IceServerHttpGet? httpGet,
  }) : this._(authorizedRequest, httpGet);

  IceServersProvider._(this._authorizedRequest, IceServerHttpGet? httpGet)
    : _httpGet = httpGet ?? ((uri, headers) => http.get(uri, headers: headers));

  void setAuthorizedRequest(IceServerAuthorizedRequest authorizedRequest) {
    _authorizedRequest = authorizedRequest;
    if (_cachedConfiguration != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < _cacheTtl) {
      return;
    }
    _authorizationGeneration++;
    _cachedConfiguration = null;
    _cachedAt = null;
    _loading = null;
  }

  Future<void> warm() async {
    await load();
  }

  Future<IceServersConfiguration> load() async {
    final cached = _cachedConfiguration;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }

    final loading = _loading;
    if (loading != null) return loading;

    final generation = _authorizationGeneration;
    final request = _loadConfiguration();
    _loading = request;
    try {
      final configuration = await request;
      if (generation == _authorizationGeneration) {
        _cachedConfiguration = configuration;
        _cachedAt = DateTime.now();
      }
      return configuration;
    } finally {
      if (generation == _authorizationGeneration) _loading = null;
    }
  }

  Future<List<Map<String, dynamic>>> getIceServers() async =>
      (await load()).iceServers;

  void warnIfNoRelay() {
    if (!(_cachedConfiguration?.relayAvailable ?? false)) {
      debugPrint(
        '[WebRTC] No TURN relay is available; calls will use STUN/host candidates.',
      );
    }
  }

  Future<IceServersConfiguration> _loadConfiguration() async {
    final authorizedRequest = _authorizedRequest;
    if (authorizedRequest == null) return _fallbackConfiguration();

    try {
      final response = await authorizedRequest((token) {
        return _httpGet(Uri.parse('$REST_URL/api/calls/ice-servers'), {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
          'Cache-Control': 'no-store',
        }).timeout(_requestTimeout);
      }).timeout(_requestTimeout);

      if (response.statusCode != 200) return _fallbackConfiguration();
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return _fallbackConfiguration();

      final rawServers = decoded['iceServers'];
      if (rawServers is! List) return _fallbackConfiguration();
      final servers = <Map<String, dynamic>>[];
      for (final entry in rawServers) {
        if (entry is Map && entry['urls'] != null) {
          servers.add(Map<String, dynamic>.from(entry));
        }
      }
      if (servers.isEmpty) return _fallbackConfiguration();

      final configuration = IceServersConfiguration(
        iceServers: servers,
        relayAvailable:
            decoded['relayAvailable'] == true && hasRelayServers(servers),
      );
      if (!configuration.relayAvailable && WebRtcConfig.hasTurn) {
        final fallback = await _fallbackConfiguration();
        if (fallback.relayAvailable) return fallback;
      }
      return configuration;
    } catch (_) {
      debugPrint('[WebRTC] Could not load ICE servers; using STUN fallback.');
      return _fallbackConfiguration();
    }
  }

  Future<IceServersConfiguration> _fallbackConfiguration() async {
    final servers = await WebRtcConfig.resolveIceServers();
    return IceServersConfiguration(
      iceServers: servers,
      relayAvailable: hasRelayServers(servers),
    );
  }

  static bool hasRelayServers(List<Map<String, dynamic>> servers) {
    for (final server in servers) {
      final urls = server['urls'];
      final values = urls is List ? urls : [urls];
      if (values.any((url) {
        final value = url?.toString().toLowerCase() ?? '';
        return value.startsWith('turn:') || value.startsWith('turns:');
      })) {
        return true;
      }
    }
    return false;
  }
}
