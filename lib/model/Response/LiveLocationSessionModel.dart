import 'dart:convert';

import 'package:love_in_chat/util/DateTimeHelper.dart';

class LiveLocationSessionData {
  final String sessionId;
  final String messageId;
  final String conversationId;
  final String userId;
  final String? username;
  final String? profileImageUrl;
  final double latitude;
  final double longitude;
  final double? heading;
  final double? speed;
  final String? label;
  final String status; // ACTIVE | ENDED | EXPIRED
  final String? eventType;
  final DateTime? startedAt;
  final DateTime? expiresAt;
  final DateTime? lastUpdatedAt;
  final DateTime? endedAt;

  const LiveLocationSessionData({
    required this.sessionId,
    required this.messageId,
    required this.conversationId,
    required this.userId,
    this.username,
    this.profileImageUrl,
    required this.latitude,
    required this.longitude,
    this.heading,
    this.speed,
    this.label,
    required this.status,
    this.eventType,
    this.startedAt,
    this.expiresAt,
    this.lastUpdatedAt,
    this.endedAt,
  });

  bool get isActive {
    if (status.toUpperCase() != 'ACTIVE') return false;
    if (expiresAt != null && !expiresAt!.isAfter(DateTime.now())) {
      return false;
    }
    return true;
  }

  String get displayLabel {
    final trimmed = label?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Live Location';
  }

  LiveLocationSessionData copyWith({
    String? sessionId,
    String? messageId,
    String? conversationId,
    String? userId,
    String? username,
    String? profileImageUrl,
    double? latitude,
    double? longitude,
    double? heading,
    double? speed,
    String? label,
    String? status,
    String? eventType,
    DateTime? startedAt,
    DateTime? expiresAt,
    DateTime? lastUpdatedAt,
    DateTime? endedAt,
  }) {
    return LiveLocationSessionData(
      sessionId: sessionId ?? this.sessionId,
      messageId: messageId ?? this.messageId,
      conversationId: conversationId ?? this.conversationId,
      userId: userId ?? this.userId,
      username: username ?? this.username,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      label: label ?? this.label,
      status: status ?? this.status,
      eventType: eventType ?? this.eventType,
      startedAt: startedAt ?? this.startedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      endedAt: endedAt ?? this.endedAt,
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  factory LiveLocationSessionData.fromJson(Map<String, dynamic> json) {
    return LiveLocationSessionData(
      sessionId: json['sessionId']?.toString() ?? '',
      messageId: json['messageId']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      username: json['username']?.toString(),
      profileImageUrl: json['profileImageUrl']?.toString(),
      latitude: _toDouble(json['latitude']) ?? 0.0,
      longitude: _toDouble(json['longitude']) ?? 0.0,
      heading: _toDouble(json['heading']),
      speed: _toDouble(json['speed']),
      label: json['label']?.toString(),
      status: (json['status']?.toString() ?? 'ACTIVE').toUpperCase(),
      eventType: json['eventType']?.toString(),
      startedAt: DateTimeHelper.parseTimestamp(json['startedAt']),
      expiresAt: DateTimeHelper.parseTimestamp(json['expiresAt']),
      lastUpdatedAt: DateTimeHelper.parseTimestamp(json['lastUpdatedAt']),
      endedAt: DateTimeHelper.parseTimestamp(json['endedAt']),
    );
  }

  static LiveLocationSessionData? tryParseFromMessage({
    required String content,
    required String messageId,
    required String conversationId,
    required String senderId,
    String? senderUsername,
    DateTime? createdAt,
  }) {
    if (content.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final lat = _toDouble(map['latitude']);
      final lng = _toDouble(map['longitude']);
      if (lat == null || lng == null) return null;

      return LiveLocationSessionData(
        sessionId: map['sessionId']?.toString() ?? '',
        messageId: messageId,
        conversationId: conversationId,
        userId: senderId,
        username: senderUsername,
        latitude: lat,
        longitude: lng,
        heading: _toDouble(map['heading']),
        speed: _toDouble(map['speed']),
        label: map['label']?.toString(),
        status: (map['status']?.toString() ?? 'ACTIVE').toUpperCase(),
        startedAt: createdAt,
        expiresAt: DateTimeHelper.parseTimestamp(map['expiresAt']),
        lastUpdatedAt:
            DateTimeHelper.parseTimestamp(map['lastUpdatedAt']) ?? createdAt,
        endedAt: DateTimeHelper.parseTimestamp(map['endedAt']),
      );
    } catch (_) {
      return null;
    }
  }
}
