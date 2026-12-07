import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api.dart';
import '../model/Response/UserResponse.dart';

class SharedProfileData {
  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String? foregroundUrl;
  final String? bio;
  final String shareToken;

  const SharedProfileData({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.foregroundUrl,
    this.bio,
    required this.shareToken,
  });

  String get effectiveName {
    final dn = displayName?.trim() ?? '';
    if (dn.isNotEmpty) return dn;
    return username.isNotEmpty ? username : 'In Love user';
  }

  factory SharedProfileData.fromJson(Map<String, dynamic> json) {
    return SharedProfileData(
      userId: (json['userId'] ?? json['id'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      displayName: json['displayName']?.toString(),
      avatarUrl: (json['avatarUrl'] ?? json['profileImageUrl'])?.toString(),
      foregroundUrl:
          (json['foregroundUrl'] ?? json['foregroundImageUrl'])?.toString(),
      bio: json['bio']?.toString(),
      shareToken:
          (json['shareToken'] ?? json['username'] ?? json['id'] ?? '')
              .toString(),
    );
  }

  factory SharedProfileData.fromUser(UserResponse user, {String? shareToken}) {
    final token = (shareToken != null && shareToken.trim().isNotEmpty)
        ? shareToken.trim()
        : (user.username.trim().isNotEmpty ? user.username.trim() : user.id);
    return SharedProfileData(
      userId: user.id,
      username: user.username,
      avatarUrl: user.profileImageUrl,
      foregroundUrl: user.foregroundImageUrl,
      shareToken: token,
    );
  }

  UserResponse toPublicUserResponse() {
    return UserResponse(
      id: userId,
      username: username,
      email: '',
      profileImageUrl: avatarUrl,
      foregroundImageUrl: foregroundUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'username': username,
        if (displayName != null && displayName!.isNotEmpty)
          'displayName': displayName,
        if (avatarUrl != null && avatarUrl!.isNotEmpty) 'avatarUrl': avatarUrl,
        if (foregroundUrl != null && foregroundUrl!.isNotEmpty)
          'foregroundUrl': foregroundUrl,
        if (bio != null && bio!.isNotEmpty) 'bio': bio,
        'shareToken': shareToken,
      };
}

class ProfileShareService {
  static const String publicWebOrigin = 'https://chat-in-love-front.vercel.app';
  static const String customScheme = 'inlove';
  static const String messagePrefix = '[[INLOVE_PROFILE]]';

  static String buildShareUrl(String shareTokenOrUsername) {
    final clean = shareTokenOrUsername.trim();
    return '$publicWebOrigin/u/${Uri.encodeComponent(clean)}';
  }

  static String encodeProfileMessage({
    required UserResponse user,
    String? shareToken,
  }) {
    final data = SharedProfileData.fromUser(user, shareToken: shareToken);
    return '$messagePrefix${json.encode(data.toJson())}';
  }

  static SharedProfileData? tryParseProfileMessage(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(messagePrefix)) return null;
    final jsonPart = trimmed.substring(messagePrefix.length).trim();
    if (jsonPart.isEmpty) return null;
    try {
      final decoded = json.decode(jsonPart);
      if (decoded is Map<String, dynamic>) {
        final parsed = SharedProfileData.fromJson(decoded);
        if (parsed.username.isEmpty && parsed.userId.isEmpty) return null;
        return parsed;
      }
    } catch (_) {}
    return null;
  }

  static String? previewLabelForText(String raw) {
    final parsed = tryParseProfileMessage(raw);
    if (parsed == null) return null;
    return '👤 Shared profile: @${parsed.username}';
  }

  static String? extractShareTokenFromUri(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (uri.scheme == customScheme) {
      if (uri.host == 'u' && segments.isNotEmpty) {
        return Uri.decodeComponent(segments.first);
      }
      if (segments.length >= 2 && segments[0] == 'u') {
        return Uri.decodeComponent(segments[1]);
      }
      return null;
    }
    if (segments.length >= 2 && segments[0] == 'u') {
      return Uri.decodeComponent(segments[1]);
    }
    return null;
  }

  /// Fetches public-safe profile metadata without requiring authentication.
  static Future<SharedProfileData?> fetchPublicSharedProfile(
    String shareToken,
  ) async {
    final clean = shareToken.trim();
    if (clean.isEmpty) return null;
    try {
      final uri = Uri.parse(
        '$REST_URL/api/public/profiles/shared/${Uri.encodeComponent(clean)}',
      );
      final response = await http.get(
        uri,
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200 && response.body.isNotEmpty) {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) {
          return SharedProfileData.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }
}
