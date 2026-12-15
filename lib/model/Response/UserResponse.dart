class UserResponse {
  final String id;
  final String username;
  final String email;
  final String? profileImageUrl;
  final String? foregroundImageUrl;
  final bool isBot;
  final bool isVerified;
  final String? shareToken;
  final String? displayName;
  final String? bio;
  final String? preferredLanguage;
  final String planTier;
  final String? planExpiresAt;

  bool get isPremium => planTier.trim().toUpperCase() == 'PREMIUM';
  String get effectiveName =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : username;

  const UserResponse({
    required this.id,
    required this.username,
    required this.email,
    this.profileImageUrl,
    this.foregroundImageUrl,
    this.isBot = false,
    this.isVerified = false,
    this.shareToken,
    this.displayName,
    this.bio,
    this.preferredLanguage,
    this.planTier = 'FREE',
    this.planExpiresAt,
  });

  factory UserResponse.fromJson(Map<String, dynamic> json) {
    return UserResponse(
      id: json['id']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      profileImageUrl: json['profileImageUrl']?.toString(),
      foregroundImageUrl: json['foregroundImageUrl']?.toString(),
      isBot: json['isBot'] == true,
      isVerified: json['isVerified'] == true,
      shareToken: json['shareToken']?.toString(),
      displayName: json['displayName']?.toString(),
      bio: json['bio']?.toString(),
      preferredLanguage: json['preferredLanguage']?.toString(),
      planTier: (json['planTier']?.toString().trim().isNotEmpty == true)
          ? json['planTier'].toString().trim().toUpperCase()
          : 'FREE',
      planExpiresAt: json['planExpiresAt']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'email': email,
        if (profileImageUrl != null) 'profileImageUrl': profileImageUrl,
        if (foregroundImageUrl != null) 'foregroundImageUrl': foregroundImageUrl,
        'isBot': isBot,
        'isVerified': isVerified,
        if (shareToken != null) 'shareToken': shareToken,
        if (displayName != null) 'displayName': displayName,
        if (bio != null) 'bio': bio,
        if (preferredLanguage != null) 'preferredLanguage': preferredLanguage,
        'planTier': planTier,
        if (planExpiresAt != null) 'planExpiresAt': planExpiresAt,
      };

  UserResponse copyWith({
    String? id,
    String? username,
    String? email,
    String? profileImageUrl,
    String? foregroundImageUrl,
    bool? isBot,
    bool? isVerified,
    String? shareToken,
    String? displayName,
    String? bio,
    String? preferredLanguage,
    String? planTier,
    String? planExpiresAt,
  }) => UserResponse(
        id: id ?? this.id,
        username: username ?? this.username,
        email: email ?? this.email,
        profileImageUrl: profileImageUrl ?? this.profileImageUrl,
        foregroundImageUrl: foregroundImageUrl ?? this.foregroundImageUrl,
        isBot: isBot ?? this.isBot,
        isVerified: isVerified ?? this.isVerified,
        shareToken: shareToken ?? this.shareToken,
        displayName: displayName ?? this.displayName,
        bio: bio ?? this.bio,
        preferredLanguage: preferredLanguage ?? this.preferredLanguage,
        planTier: planTier ?? this.planTier,
        planExpiresAt: planExpiresAt ?? this.planExpiresAt,
      );
}
