import 'DeviceLocationRequest.dart';

/// Login payload (Bridge Pattern: LOCAL or GOOGLE).
///
/// Mirrors the backend DTO:
/// - LOCAL: `{ "email": ..., "password": ..., "location": ..., "deviceName": ..., "deviceType": ... }`
/// - GOOGLE: `{ "provider": "GOOGLE", "idToken": ..., "username": ..., "location": ..., ... }`
class LoginRequest {
  final String provider;
  final String? email;
  final String? password;
  final String? idToken;
  final String? username;

  /// Optional location of the device, captured when the app is opened.
  final DeviceLocationRequest? location;

  /// Optional name of the device ("Samsung SM-G991B").
  final String? deviceName;

  /// Optional type of the device (ANDROID / IOS / WEB / DESKTOP).
  final String? deviceType;

  LoginRequest({
    this.provider = 'LOCAL',
    required String this.email,
    required String this.password,
    this.location,
    this.deviceName,
    this.deviceType,
  })  : idToken = null,
        username = null;

  LoginRequest.google({
    required String this.idToken,
    this.username,
    this.location,
    this.deviceName,
    this.deviceType,
  })  : provider = 'GOOGLE',
        email = null,
        password = null;

  factory LoginRequest.fromJson(Map<String, dynamic> json) {
    final location = json['location'] == null
        ? null
        : DeviceLocationRequest.fromJson(
            Map<String, dynamic>.from(json['location'] as Map));
    final provider = (json['provider'] as String?)?.toUpperCase() ?? 'LOCAL';
    if (provider == 'GOOGLE') {
      return LoginRequest.google(
        idToken: json['idToken'] ?? '',
        username: json['username'],
        location: location,
        deviceName: json['deviceName'],
        deviceType: json['deviceType'],
      );
    }
    return LoginRequest(
      provider: provider,
      email: json['email'] ?? '',
      password: json['password'] ?? '',
      location: location,
      deviceName: json['deviceName'],
      deviceType: json['deviceType'],
    );
  }

  Map<String, dynamic> toJson() {
    if (provider == 'GOOGLE') {
      return {
        'provider': 'GOOGLE',
        'idToken': idToken,
        if (username != null && username!.trim().isNotEmpty)
          'username': username!.trim(),
        if (location != null) 'location': location!.toJson(),
        if (deviceName != null) 'deviceName': deviceName,
        if (deviceType != null) 'deviceType': deviceType,
      };
    }
    return {
      'email': email,
      'password': password,
      if (location != null) 'location': location!.toJson(),
      if (deviceName != null) 'deviceName': deviceName,
      if (deviceType != null) 'deviceType': deviceType,
    };
  }
}
