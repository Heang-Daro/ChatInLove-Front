import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api/api.dart';

class UserPresence {
  final String userId;
  final bool online;
  final DateTime? lastSeen; // null when online

  const UserPresence({
    required this.userId,
    required this.online,
    this.lastSeen,
  });

  factory UserPresence.fromJson(Map<String, dynamic> j) {
    final lastSeenMs = j['lastSeen'] as int? ??
        (j['lastSeen'] is num ? (j['lastSeen'] as num).toInt() : 0);
    return UserPresence(
      userId: j['userId']?.toString() ?? '',
      online: j['online'] == true || j['online']?.toString() == 'true',
      lastSeen: lastSeenMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(lastSeenMs, isUtc: true).toLocal()
          : null,
    );
  }
}

class PresenceService extends ChangeNotifier {
  static final PresenceService _instance = PresenceService._internal();
  factory PresenceService() => _instance;
  PresenceService._internal();

  final Map<String, UserPresence> _presence = {};

  Stream<UserPresence> get onChange => _controller.stream;
  final _controller = StreamController<UserPresence>.broadcast();

  void updateFromMap(Map<String, dynamic> data) {
    final p = UserPresence.fromJson(data);
    if (p.userId.isEmpty) return;
    _presence[p.userId] = p;
    _controller.add(p);
    notifyListeners();
  }

  bool isOnline(String userId) => _presence[userId]?.online ?? false;

  UserPresence? get(String userId) => _presence[userId];

  String lastSeenLabel(String userId) {
    final p = _presence[userId];
    if (p == null) return '';
    if (p.online) return 'Online';
    final ls = p.lastSeen;
    if (ls == null) return 'Offline';
    final diff = DateTime.now().difference(ls);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Future<UserPresence?> fetchPresence(String userId, String token) async {
    try {
      final resp = await http.get(
        Uri.parse('$REST_URL/api/users/$userId/presence'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final p = UserPresence.fromJson(json.decode(resp.body));
        _presence[p.userId] = p;
        notifyListeners();
        return p;
      }
    } catch (e) {
      debugPrint('[Presence] fetchPresence error: $e');
    }
    return null;
  }

  Future<List<UserPresence>> fetchOnlineUsers(String token) async {
    try {
      final resp = await http.get(
        Uri.parse('$REST_URL/api/users/online'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final List data = json.decode(resp.body);
        final list = data
            .map((e) => UserPresence.fromJson(e as Map<String, dynamic>))
            .where((p) => p.userId.isNotEmpty)
            .toList();
        for (final p in list) {
          _presence[p.userId] = p;
        }
        notifyListeners();
        return list;
      }
    } catch (e) {
      debugPrint('[Presence] fetchOnlineUsers error: $e');
    }
    return [];
  }
}
