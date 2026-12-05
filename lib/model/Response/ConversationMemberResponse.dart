import '../../util/DateTimeHelper.dart';

class ConversationMemberResponse {
  final String userId;
  final String username;
  final String role;
  final DateTime? joinedAt;
  final DateTime? leftAt;
  final String? profileImageUrl;

  ConversationMemberResponse({
    required this.userId,
    required this.username,
    required this.role,
    this.joinedAt,
    this.leftAt,
    this.profileImageUrl,
  });

  factory ConversationMemberResponse.fromJson(Map<String, dynamic> json) {
    return ConversationMemberResponse(
      userId: json['userId']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      joinedAt: DateTimeHelper.parseTimestamp(json['joinedAt']),
      leftAt: DateTimeHelper.parseTimestamp(json['leftAt']),
      profileImageUrl: json['profileImageUrl']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'username': username,
      'role': role,
      'joinedAt': joinedAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(joinedAt!),
      'leftAt': leftAt == null ? null : DateTimeHelper.toUtcIso8601(leftAt!),
      'profileImageUrl': profileImageUrl,
    };
  }
}
