class AuthResponse {
  final String userId;
  final String accessToken;
  final String refreshToken;
  final int expiresIn; // Maps from Java Long
  final String tokenType;
  final String? username;
  final bool isNewUser;

  AuthResponse({
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.tokenType,
    this.username,
    this.isNewUser = false,
  });

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      userId: json['userId'] ?? '',
      accessToken: json['accessToken'] ?? '',
      refreshToken: json['refreshToken'] ?? '',
      expiresIn: json['expiresIn'] ?? 0,
      tokenType: json['tokenType'] ?? '',
      username: json['username'] as String?,
      isNewUser: json['isNewUser'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'accessToken': accessToken,
      'refreshToken': refreshToken,
      'expiresIn': expiresIn,
      'tokenType': tokenType,
      if (username != null) 'username': username,
      'isNewUser': isNewUser,
    };
  }
}