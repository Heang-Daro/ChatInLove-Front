class BotCommandItem {
  final String command;
  final String description;

  const BotCommandItem({
    required this.command,
    required this.description,
  });

  factory BotCommandItem.fromJson(Map<String, dynamic> json) {
    return BotCommandItem(
      command: json['command']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'command': command,
        'description': description,
      };
}

class BotAutoReplyRule {
  final String trigger;
  final String response;

  const BotAutoReplyRule({
    required this.trigger,
    required this.response,
  });

  factory BotAutoReplyRule.fromJson(Map<String, dynamic> json) {
    return BotAutoReplyRule(
      trigger: json['trigger']?.toString() ?? '',
      response: json['response']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'trigger': trigger,
        'response': response,
      };
}

class BotResponse {
  final String id;
  final String botUserId;
  final String name;
  final String username;
  final String? description;
  final String? profileImageUrl;
  final String ownerId;
  final String? botToken;
  final String? webhookUrl;
  final bool hasWebhookSecret;
  final List<BotCommandItem> commands;
  final List<BotAutoReplyRule> autoReplyRules;
  final bool isActive;
  final bool isVerified;
  final bool allowCalls;
  final bool allowVoice;
  final bool allowFiles;
  final bool allowGroupInvite;
  final bool receiveAllGroupMessages;
  final String? createdAt;
  final String? updatedAt;

  const BotResponse({
    required this.id,
    required this.botUserId,
    required this.name,
    required this.username,
    this.description,
    this.profileImageUrl,
    required this.ownerId,
    this.botToken,
    this.webhookUrl,
    this.hasWebhookSecret = false,
    this.commands = const [],
    this.autoReplyRules = const [],
    this.isActive = true,
    this.isVerified = false,
    this.allowCalls = false,
    this.allowVoice = false,
    this.allowFiles = true,
    this.allowGroupInvite = true,
    this.receiveAllGroupMessages = false,
    this.createdAt,
    this.updatedAt,
  });

  factory BotResponse.fromJson(Map<String, dynamic> json) {
    final rawCommands = json['commands'];
    final rawRules = json['autoReplyRules'];
    return BotResponse(
      id: json['id']?.toString() ?? '',
      botUserId: json['botUserId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      description: json['description']?.toString(),
      profileImageUrl: json['profileImageUrl']?.toString(),
      ownerId: json['ownerId']?.toString() ?? '',
      botToken: json['botToken']?.toString(),
      webhookUrl: json['webhookUrl']?.toString(),
      hasWebhookSecret: json['hasWebhookSecret'] == true,
      commands: rawCommands is List
          ? rawCommands
              .whereType<Map>()
              .map(
                (e) => BotCommandItem.fromJson(
                  e.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
              .toList()
          : const [],
      autoReplyRules: rawRules is List
          ? rawRules
              .whereType<Map>()
              .map(
                (e) => BotAutoReplyRule.fromJson(
                  e.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
              .toList()
          : const [],
      isActive: json['isActive'] != false,
      isVerified: json['isVerified'] == true,
      allowCalls: json['allowCalls'] == true,
      allowVoice: json['allowVoice'] == true,
      allowFiles: json['allowFiles'] != false,
      allowGroupInvite: json['allowGroupInvite'] != false,
      receiveAllGroupMessages: json['receiveAllGroupMessages'] == true,
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}
