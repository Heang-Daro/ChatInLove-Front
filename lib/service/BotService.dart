import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import '../api/api.dart';
import '../model/Response/BotResponse.dart';
import '../provider/AuthProvider.dart';

class BotService {
  static String get _baseUrl => '$REST_URL/api/bots';

  static final ValueNotifier<int> botNamesVersion = ValueNotifier<int>(0);
  static final Map<String, String> _botNamesByUserId = {};
  static final Map<String, String> _botNamesByUsername = {};
  static final Map<String, BotResponse> _botsByUserId = {};
  static final Map<String, BotResponse> _botsByUsername = {};
  static Future<void>? _warmFuture;

  static void cacheBots(Iterable<BotResponse> bots) {
    bool changed = false;
    for (final bot in bots) {
      final name = bot.name.trim();
      final uid = bot.botUserId.trim();
      final uname = bot.username.trim().toLowerCase();
      if (uid.isNotEmpty) {
        if (_botsByUserId[uid]?.commands.length != bot.commands.length ||
            _botsByUserId[uid]?.name != bot.name) {
          changed = true;
        }
        _botsByUserId[uid] = bot;
        if (name.isNotEmpty && _botNamesByUserId[uid] != name) {
          _botNamesByUserId[uid] = name;
          changed = true;
        }
      }
      if (uname.isNotEmpty) {
        if (_botsByUsername[uname]?.commands.length != bot.commands.length ||
            _botsByUsername[uname]?.name != bot.name) {
          changed = true;
        }
        _botsByUsername[uname] = bot;
        if (name.isNotEmpty && _botNamesByUsername[uname] != name) {
          _botNamesByUsername[uname] = name;
          changed = true;
        }
      }
    }
    if (changed) {
      botNamesVersion.value++;
    }
  }

  static BotResponse? cachedBot({String? userId, String? username}) {
    final uid = userId?.trim() ?? '';
    if (uid.isNotEmpty) {
      final byId = _botsByUserId[uid];
      if (byId != null) return byId;
    }
    final uname = username?.trim().toLowerCase() ?? '';
    if (uname.isNotEmpty) {
      final byUname = _botsByUsername[uname];
      if (byUname != null) return byUname;
    }
    return null;
  }

  static String? cachedBotName({String? userId, String? username}) {
    final uid = userId?.trim() ?? '';
    if (uid.isNotEmpty) {
      final byId = _botNamesByUserId[uid];
      if (byId != null && byId.isNotEmpty) return byId;
    }
    final uname = username?.trim().toLowerCase() ?? '';
    if (uname.isNotEmpty) {
      final byUname = _botNamesByUsername[uname];
      if (byUname != null && byUname.isNotEmpty) return byUname;
    }
    return null;
  }

  static Future<void> warmBotNameCache(AuthProvider auth) {
    if (_warmFuture != null) return _warmFuture!;
    _warmFuture = Future.wait<void>([
      fetchFeaturedBots(auth).then((_) {}).catchError((_) {}),
      fetchMyBots(auth).then((_) {}).catchError((_) {}),
    ]).whenComplete(() {
      _warmFuture = null;
    });
    return _warmFuture!;
  }

  static Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  static String _errorFrom(http.Response res, String fallback) {
    try {
      final decoded = json.decode(res.body);
      if (decoded is Map && decoded['message'] is String) {
        return decoded['message'] as String;
      }
    } catch (_) {}
    return fallback;
  }

  static Future<List<BotResponse>> fetchFeaturedBots(AuthProvider auth) async {
    final res = await auth.authorizedRequest(
      (token) => http.get(
        Uri.parse('$_baseUrl/featured'),
        headers: _headers(token),
      ),
    );
    if (res.statusCode == 200) {
      final decoded = json.decode(res.body);
      final rawList = decoded is List
          ? decoded
          : (decoded is Map && decoded['content'] is List
              ? decoded['content'] as List
              : const []);
      final bots = rawList
          .whereType<Map>()
          .map(
            (e) => BotResponse.fromJson(
              e.map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
          .toList();
      cacheBots(bots);
      return bots;
    }
    throw Exception(_errorFrom(res, 'Could not load featured bots'));
  }

  static Future<List<BotResponse>> fetchMyBots(AuthProvider auth) async {
    final res = await auth.authorizedRequest(
      (token) => http.get(
        Uri.parse('$_baseUrl/my'),
        headers: _headers(token),
      ),
    );
    if (res.statusCode == 200) {
      final decoded = json.decode(res.body);
      if (decoded is List) {
        final bots = decoded
            .whereType<Map>()
            .map(
              (e) => BotResponse.fromJson(
                e.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList();
        cacheBots(bots);
        return bots;
      }
    }
    throw Exception(_errorFrom(res, 'Could not load bots'));
  }

  static Future<BotResponse> createBot(
    AuthProvider auth, {
    required String name,
    required String username,
    String? description,
  }) async {
    final res = await auth.authorizedRequest(
      (token) => http.post(
        Uri.parse(_baseUrl),
        headers: _headers(token),
        body: json.encode({
          'name': name.trim(),
          'username': username.trim().toLowerCase(),
          if (description != null && description.trim().isNotEmpty)
            'description': description.trim(),
        }),
      ),
    );
    if (res.statusCode == 200 || res.statusCode == 201) {
      return BotResponse.fromJson(
        Map<String, dynamic>.from(json.decode(res.body) as Map),
      );
    }
    throw Exception(_errorFrom(res, 'Could not create bot'));
  }

  static Future<BotResponse> updateBotSettings(
    AuthProvider auth,
    String botId, {
    String? name,
    String? description,
    String? webhookUrl,
    String? webhookSecret,
    List<BotCommandItem>? commands,
    List<BotAutoReplyRule>? autoReplyRules,
    bool? isActive,
    bool? allowCalls,
    bool? allowVoice,
    bool? allowFiles,
    bool? allowGroupInvite,
    bool? receiveAllGroupMessages,
  }) async {
    final body = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (description != null) 'description': description.trim(),
      if (webhookUrl != null) 'webhookUrl': webhookUrl.trim(),
      if (webhookSecret != null && webhookSecret.trim().isNotEmpty)
        'webhookSecret': webhookSecret.trim(),
      if (commands != null)
        'commands': commands.map((c) => c.toJson()).toList(),
      if (autoReplyRules != null)
        'autoReplyRules': autoReplyRules.map((r) => r.toJson()).toList(),
      if (isActive != null) 'isActive': isActive,
      if (allowCalls != null) 'allowCalls': allowCalls,
      if (allowVoice != null) 'allowVoice': allowVoice,
      if (allowFiles != null) 'allowFiles': allowFiles,
      if (allowGroupInvite != null) 'allowGroupInvite': allowGroupInvite,
      if (receiveAllGroupMessages != null)
        'receiveAllGroupMessages': receiveAllGroupMessages,
    };

    final res = await auth.authorizedRequest(
      (token) => http.put(
        Uri.parse('$_baseUrl/$botId/settings'),
        headers: _headers(token),
        body: json.encode(body),
      ),
    );
    if (res.statusCode == 200) {
      final bot = BotResponse.fromJson(
        Map<String, dynamic>.from(json.decode(res.body) as Map),
      );
      cacheBots([bot]);
      return bot;
    }
    throw Exception(_errorFrom(res, 'Could not update bot settings'));
  }

  static Future<BotResponse> regenerateToken(
    AuthProvider auth,
    String botId,
  ) async {
    final res = await auth.authorizedRequest(
      (token) => http.post(
        Uri.parse('$_baseUrl/$botId/regenerate-token'),
        headers: _headers(token),
      ),
    );
    if (res.statusCode == 200) {
      return BotResponse.fromJson(
        Map<String, dynamic>.from(json.decode(res.body) as Map),
      );
    }
    throw Exception(_errorFrom(res, 'Could not regenerate bot token'));
  }

  static MediaType _imageMediaType(String filename) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    if (lower.endsWith('.gif')) return MediaType('image', 'gif');
    return MediaType('image', 'jpeg');
  }

  static Future<BotResponse> uploadBotProfileImage(
    AuthProvider auth,
    String botId, {
    required List<int> bytes,
    required String filename,
  }) async {
    final resolvedName = filename.isNotEmpty ? filename : 'bot_avatar.jpg';
    final res = await auth.authorizedRequest((token) async {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$_baseUrl/$botId/profile-image'),
      );
      req.headers['Authorization'] = 'Bearer $token';
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: resolvedName,
          contentType: _imageMediaType(resolvedName),
        ),
      );
      final streamed = await req.send();
      return http.Response.fromStream(streamed);
    });
    if (res.statusCode == 200 || res.statusCode == 201) {
      return BotResponse.fromJson(
        Map<String, dynamic>.from(json.decode(res.body) as Map),
      );
    }
    throw Exception(_errorFrom(res, 'Could not upload bot profile photo'));
  }

  static Future<void> deleteBot(AuthProvider auth, String botId) async {
    final res = await auth.authorizedRequest(
      (token) => http.delete(
        Uri.parse('$_baseUrl/$botId'),
        headers: _headers(token),
      ),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw Exception(_errorFrom(res, 'Could not delete bot'));
    }
  }
}
