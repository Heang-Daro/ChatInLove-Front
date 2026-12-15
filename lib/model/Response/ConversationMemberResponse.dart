import '../../util/DateTimeHelper.dart';

class MemberPermissions {
  final bool canSendMessages;
  final bool canSendMedia;
  final bool canAddMembers;
  final bool canRemoveMembers;
  final bool canEditGroupInfo;
  final bool canStartCalls;

  const MemberPermissions({
    this.canSendMessages = true,
    this.canSendMedia = true,
    this.canAddMembers = false,
    this.canRemoveMembers = false,
    this.canEditGroupInfo = false,
    this.canStartCalls = true,
  });

  factory MemberPermissions.defaultsForRole(String role) {
    final upper = role.toUpperCase();
    final isLeader = upper == 'OWNER' || upper == 'ADMIN';
    return MemberPermissions(
      canSendMessages: true,
      canSendMedia: true,
      canAddMembers: isLeader,
      canRemoveMembers: isLeader,
      canEditGroupInfo: isLeader,
      canStartCalls: true,
    );
  }

  factory MemberPermissions.fromJson(
    Map<String, dynamic>? json, {
    String role = 'MEMBER',
  }) {
    final fallback = MemberPermissions.defaultsForRole(role);
    if (json == null) return fallback;
    return MemberPermissions(
      canSendMessages:
          json['canSendMessages'] as bool? ?? fallback.canSendMessages,
      canSendMedia: json['canSendMedia'] as bool? ?? fallback.canSendMedia,
      canAddMembers: json['canAddMembers'] as bool? ?? fallback.canAddMembers,
      canRemoveMembers:
          json['canRemoveMembers'] as bool? ?? fallback.canRemoveMembers,
      canEditGroupInfo:
          json['canEditGroupInfo'] as bool? ?? fallback.canEditGroupInfo,
      canStartCalls: json['canStartCalls'] as bool? ?? fallback.canStartCalls,
    );
  }

  Map<String, bool> toJson() => {
        'canSendMessages': canSendMessages,
        'canSendMedia': canSendMedia,
        'canAddMembers': canAddMembers,
        'canRemoveMembers': canRemoveMembers,
        'canEditGroupInfo': canEditGroupInfo,
        'canStartCalls': canStartCalls,
      };

  MemberPermissions copyWith({
    bool? canSendMessages,
    bool? canSendMedia,
    bool? canAddMembers,
    bool? canRemoveMembers,
    bool? canEditGroupInfo,
    bool? canStartCalls,
  }) {
    return MemberPermissions(
      canSendMessages: canSendMessages ?? this.canSendMessages,
      canSendMedia: canSendMedia ?? this.canSendMedia,
      canAddMembers: canAddMembers ?? this.canAddMembers,
      canRemoveMembers: canRemoveMembers ?? this.canRemoveMembers,
      canEditGroupInfo: canEditGroupInfo ?? this.canEditGroupInfo,
      canStartCalls: canStartCalls ?? this.canStartCalls,
    );
  }
}

class ConversationMemberResponse {
  final String userId;
  final String username;
  final String? displayName;
  final String role;
  final DateTime? joinedAt;
  final DateTime? leftAt;
  final String? profileImageUrl;
  final MemberPermissions permissions;
  final bool isBot;
  final bool isVerified;

  String get effectiveName =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : username;

  ConversationMemberResponse({
    required this.userId,
    required this.username,
    this.displayName,
    required this.role,
    this.joinedAt,
    this.leftAt,
    this.profileImageUrl,
    MemberPermissions? permissions,
    this.isBot = false,
    this.isVerified = false,
  }) : permissions = permissions ?? MemberPermissions.defaultsForRole(role);

  factory ConversationMemberResponse.fromJson(Map<String, dynamic> json) {
    final role = json['role']?.toString() ?? 'MEMBER';
    final rawPerms = json['permissions'];
    Map<String, dynamic>? permsMap;
    if (rawPerms is Map<String, dynamic>) {
      permsMap = rawPerms;
    } else if (rawPerms is Map) {
      permsMap = rawPerms.map((k, v) => MapEntry(k.toString(), v));
    }

    return ConversationMemberResponse(
      userId: json['userId']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      displayName:
          (json['displayName'] ?? json['name'] ?? json['botName'])?.toString(),
      role: role,
      joinedAt: DateTimeHelper.parseTimestamp(json['joinedAt']),
      leftAt: DateTimeHelper.parseTimestamp(json['leftAt']),
      profileImageUrl: json['profileImageUrl']?.toString(),
      permissions: MemberPermissions.fromJson(permsMap, role: role),
      isBot: json['isBot'] == true,
      isVerified: json['isVerified'] == true,
    );
  }

  ConversationMemberResponse copyWith({
    String? userId,
    String? username,
    String? displayName,
    String? role,
    DateTime? joinedAt,
    DateTime? leftAt,
    String? profileImageUrl,
    MemberPermissions? permissions,
    bool? isBot,
    bool? isVerified,
  }) {
    return ConversationMemberResponse(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      joinedAt: joinedAt ?? this.joinedAt,
      leftAt: leftAt ?? this.leftAt,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      permissions: permissions ?? this.permissions,
      isBot: isBot ?? this.isBot,
      isVerified: isVerified ?? this.isVerified,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'username': username,
      if (displayName != null) 'displayName': displayName,
      'role': role,
      'joinedAt': joinedAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(joinedAt!),
      'leftAt': leftAt == null ? null : DateTimeHelper.toUtcIso8601(leftAt!),
      'profileImageUrl': profileImageUrl,
      'permissions': permissions.toJson(),
      'isBot': isBot,
      'isVerified': isVerified,
    };
  }
}
