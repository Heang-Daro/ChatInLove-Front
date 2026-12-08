import '../emun/ConversationStatus.dart';
import '../emun/ConversationType.dart';
import '../../util/DateTimeHelper.dart';
import 'ConversationMemberResponse.dart';
import 'MessageResponse.dart';

class ConversationResponse {
  final String id;
  final ConversationType type;
  final String? name;
  final String? description;
  final DateTime? createdAt;
  final DateTime? lastMessageAt;
  final List<ConversationMemberResponse> members;
  final MessageResponse? lastMessage;
  final ConversationStatus status;
  final String? requesterId;
  final String? backgroundTemplate;
  final String? avatarUrl;

  ConversationResponse({
    required this.id,
    required this.type,
    this.name,
    this.description,
    this.createdAt,
    this.lastMessageAt,
    required this.members,
    this.lastMessage,
    this.status = ConversationStatus.ACCEPTED,
    this.requesterId,
    this.backgroundTemplate,
    this.avatarUrl,
  });

  ConversationResponse copyWith({
    String? name,
    String? description,
    DateTime? lastMessageAt,
    List<ConversationMemberResponse>? members,
    MessageResponse? lastMessage,
    ConversationStatus? status,
    String? requesterId,
    String? backgroundTemplate,
    bool clearBackgroundTemplate = false,
    String? avatarUrl,
  }) {
    return ConversationResponse(
      id: id,
      type: type,
      name: name ?? this.name,
      description: description ?? this.description,
      createdAt: createdAt,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      members: members ?? this.members,
      lastMessage: lastMessage ?? this.lastMessage,
      status: status ?? this.status,
      requesterId: requesterId ?? this.requesterId,
      backgroundTemplate: clearBackgroundTemplate
          ? null
          : (backgroundTemplate ?? this.backgroundTemplate),
      avatarUrl: avatarUrl ?? this.avatarUrl,
    );
  }

  factory ConversationResponse.fromJson(Map<String, dynamic> json) {
    return ConversationResponse(
      id: json['id'] ?? '',
      type: json['type'] is String
          ? ConversationType.values.firstWhere(
              (e) =>
                  e.name.toUpperCase() ==
                  (json['type'] as String).toUpperCase(),
              orElse: () => ConversationType.PRIVATE,
            )
          : ConversationType.GROUP,
      name: json['name'],
      description: json['description'],
      createdAt: DateTimeHelper.parseTimestamp(json['createdAt']),
      lastMessageAt: DateTimeHelper.parseTimestamp(json['lastMessageAt']),
      members: json['members'] != null
          ? (json['members'] as List)
                .map((e) => ConversationMemberResponse.fromJson(e))
                .toList()
          : [],
      lastMessage: json['lastMessage'] != null
          ? MessageResponse.fromJson(json['lastMessage'])
          : null,
      status: ConversationStatus.fromJson(json['status']),
      requesterId: json['requesterId']?.toString(),
      backgroundTemplate: json['backgroundTemplate']?.toString(),
      avatarUrl: (json['avatarUrl'] ??
              json['profileImageUrl'] ??
              json['groupImageUrl'] ??
              json['imageUrl'])
          ?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'name': name,
      'description': description,
      'createdAt': createdAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(createdAt!),
      'lastMessageAt': lastMessageAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(lastMessageAt!),
      'members': members.map((e) => e.toJson()).toList(),
      'lastMessage': lastMessage?.toJson(),
      'status': status.name,
      'requesterId': requesterId,
      'backgroundTemplate': backgroundTemplate,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
    };
  }
}
