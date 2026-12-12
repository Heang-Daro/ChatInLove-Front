import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../model/Response/LiveLocationSessionModel.dart';
import '../provider/AuthProvider.dart';
import '../service/IHttpClient.dart';
import '../service/IStompService.dart';
import '../service/LiveLocationBackgroundService.dart';
import '../service/StompService.dart';

class LiveLocationController extends ChangeNotifier {
  final IHttpClient _httpClient;
  final Map<String, Map<String, LiveLocationSessionData>>
      _liveLocationsByConversation = {};
  int _sessionEpoch = 0;

  LiveLocationController({IHttpClient? httpClient})
      : _httpClient = httpClient ?? const DefaultHttpClient();

  int get sessionEpoch => _sessionEpoch;

  List<LiveLocationSessionData> activeLiveLocationsFor(String conversationId) {
    final map = _liveLocationsByConversation[conversationId];
    if (map == null || map.isEmpty) return const [];
    final active = map.values.where((s) => s.isActive).toList()
      ..sort(
        (a, b) => (b.startedAt ?? DateTime(0)).compareTo(
          a.startedAt ?? DateTime(0),
        ),
      );
    return active;
  }

  LiveLocationSessionData? liveLocationBySession(
    String conversationId,
    String sessionId,
  ) {
    return _liveLocationsByConversation[conversationId]?[sessionId];
  }

  void upsertLiveLocationSession(LiveLocationSessionData session) {
    if (session.conversationId.isEmpty || session.sessionId.isEmpty) return;
    final bySession = _liveLocationsByConversation.putIfAbsent(
      session.conversationId,
      () => {},
    );
    if (session.status == 'ACTIVE') {
      // Backend closes any prior ACTIVE session by the same user in this chat.
      bySession.updateAll((key, existing) {
        if (existing.userId == session.userId &&
            existing.sessionId != session.sessionId &&
            existing.status == 'ACTIVE') {
          return existing.copyWith(status: 'ENDED');
        }
        return existing;
      });
    }
    bySession[session.sessionId] = session;
  }

  void handleLiveLocationEvent(Map<String, dynamic> raw) {
    try {
      final event = LiveLocationSessionData.fromJson(raw);
      if (event.conversationId.isEmpty || event.sessionId.isEmpty) return;

      upsertLiveLocationSession(event);

      if (event.eventType == 'LIVE_LOCATION_ENDED' ||
          event.eventType == 'LIVE_LOCATION_EXPIRED' ||
          event.status != 'ACTIVE') {
        if (LiveLocationBackgroundService.activeSessionId == event.sessionId) {
          unawaited(LiveLocationBackgroundService.stop());
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Error handling live location event: $e');
    }
  }

  Future<void> fetchActiveLiveLocations(
    AuthProvider authProvider,
    String conversationId, {
    required String baseUrl,
    required Map<String, String> Function(String token) headers,
    required Duration timeout,
  }) async {
    final epoch = _sessionEpoch;
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.get(
              Uri.parse('$baseUrl/$conversationId/live-locations'),
              headers: headers(token),
            );
          })
          .timeout(timeout);

      if (epoch != _sessionEpoch) return;

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          final Map<String, LiveLocationSessionData> next = {};
          for (final item in decoded.whereType<Map>()) {
            final session = LiveLocationSessionData.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (session.sessionId.isNotEmpty) {
              next[session.sessionId] = session;
            }
          }
          _liveLocationsByConversation[conversationId] = next;
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('Error fetching active live locations: $e');
    }
  }

  Future<LiveLocationSessionData?> startLiveLocation(
    AuthProvider authProvider,
    String conversationId,
    IStompService stompService, {
    required double latitude,
    required double longitude,
    required int durationSeconds,
    String? label,
    double? heading,
    double? speed,
    String chatTitle = 'Chat',
    required String baseUrl,
    required Map<String, String> Function(String token) headers,
    required Duration timeout,
  }) async {
    final epoch = _sessionEpoch;
    try {
      final body = <String, dynamic>{
        'latitude': latitude,
        'longitude': longitude,
        'durationSeconds': durationSeconds,
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
        if (heading != null) 'heading': heading,
        if (speed != null) 'speed': speed,
      };

      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$baseUrl/$conversationId/live-locations'),
              headers: headers(token),
              body: jsonEncode(body),
            );
          })
          .timeout(timeout);

      if (epoch != _sessionEpoch) return null;

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final session = LiveLocationSessionData.fromJson(decoded);
        upsertLiveLocationSession(session);
        stompService.subscribeToLiveLocation(
          conversationId,
          handleLiveLocationEvent,
        );

        final token = authProvider.accessToken ?? '';
        final expiresAt =
            session.expiresAt ??
            DateTime.now().add(Duration(seconds: durationSeconds));

        if (token.isNotEmpty && session.sessionId.isNotEmpty) {
          await LiveLocationBackgroundService.start(
            accessToken: token,
            conversationId: conversationId,
            sessionId: session.sessionId,
            expiresAt: expiresAt,
            chatTitle: chatTitle,
            onFallbackPosition: (pos) {
              if (stompService.isConnected) {
                stompService.sendLiveLocationUpdate(
                  conversationId,
                  sessionId: session.sessionId,
                  latitude: pos.latitude,
                  longitude: pos.longitude,
                  heading: pos.heading >= 0 ? pos.heading : null,
                  speed: pos.speed >= 0 ? pos.speed : null,
                );
              } else {
                unawaited(
                  updateLiveLocationRest(
                    authProvider,
                    conversationId,
                    session.sessionId,
                    latitude: pos.latitude,
                    longitude: pos.longitude,
                    heading: pos.heading >= 0 ? pos.heading : null,
                    speed: pos.speed >= 0 ? pos.speed : null,
                    baseUrl: baseUrl,
                    headers: headers,
                    timeout: timeout,
                  ),
                );
              }
            },
            onExpired: () {
              final cur = liveLocationBySession(
                conversationId,
                session.sessionId,
              );
              if (cur != null) {
                upsertLiveLocationSession(cur.copyWith(status: 'EXPIRED'));
                notifyListeners();
              }
            },
          );
        }

        notifyListeners();
        return session;
      }
      return null;
    } catch (e) {
      debugPrint('Error starting live location: $e');
      return null;
    }
  }

  Future<bool> updateLiveLocationRest(
    AuthProvider authProvider,
    String conversationId,
    String sessionId, {
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
    String? label,
    required String baseUrl,
    required Map<String, String> Function(String token) headers,
    required Duration timeout,
  }) async {
    final epoch = _sessionEpoch;
    try {
      final body = <String, dynamic>{
        'latitude': latitude,
        'longitude': longitude,
        if (heading != null) 'heading': heading,
        if (speed != null) 'speed': speed,
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
      };
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.patch(
              Uri.parse(
                '$baseUrl/$conversationId/live-locations/$sessionId',
              ),
              headers: headers(token),
              body: jsonEncode(body),
            );
          })
          .timeout(timeout);

      if (epoch != _sessionEpoch) return false;

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        upsertLiveLocationSession(LiveLocationSessionData.fromJson(decoded));
        notifyListeners();
        return true;
      }
      if (response.statusCode == 409 || response.statusCode == 410) {
        await LiveLocationBackgroundService.stop();
      }
      return false;
    } catch (e) {
      debugPrint('Error updating live location: $e');
      return false;
    }
  }

  Future<bool> stopLiveLocation(
    AuthProvider authProvider,
    String conversationId,
    String sessionId, {
    required String baseUrl,
    required Map<String, String> Function(String token) headers,
    required Duration timeout,
  }) async {
    final epoch = _sessionEpoch;
    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse(
                '$baseUrl/$conversationId/live-locations/$sessionId/stop',
              ),
              headers: headers(token),
            );
          })
          .timeout(timeout);

      if (epoch != _sessionEpoch) return false;

      if (response.statusCode == 200 ||
          response.statusCode == 204 ||
          response.statusCode == 404 ||
          response.statusCode == 410) {
        if (LiveLocationBackgroundService.activeSessionId == sessionId) {
          await LiveLocationBackgroundService.stop();
        }
        final existing = liveLocationBySession(conversationId, sessionId);
        if (existing != null) {
          upsertLiveLocationSession(
            existing.copyWith(status: 'ENDED', endedAt: DateTime.now()),
          );
        }
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error stopping live location: $e');
      return false;
    }
  }

  void reset() {
    _sessionEpoch++;
    _liveLocationsByConversation.clear();
    notifyListeners();
  }
}
