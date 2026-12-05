import '../../util/DateTimeHelper.dart';

/// A device session (an active login) of the current account.
///
/// Mirrors the backend record `DeviceSessionResponse`:
/// ```java
/// @Builder
/// public record DeviceSessionResponse(
///         String id,
///         String deviceName,
///         DeviceType deviceType,
///         String ipAddress,
///         Double mapX,
///         Double mapY,
///         String city,
///         String country,
///         Instant locationUpdatedAt,
///         Instant lastActiveAt,
///         Instant expiresAt,
///         boolean revoked,
///         boolean currentDevice   // <- is this the device of the request?
/// ) {}
/// ```
class DeviceSessionResponse {
  final String id;
  final String deviceName;
  final String deviceType; // Can be mapped to an enum if needed
  final String ipAddress;

  /// Latitude of the device (null when the device did not report a position).
  final double? mapX;

  /// Longitude of the device.
  final double? mapY;

  /// City of the last known position.
  final String? city;

  /// Country of the last known position.
  final String? country;

  /// When the position was refreshed the last time.
  final DateTime? locationUpdatedAt;

  final DateTime? lastActiveAt;
  final DateTime? expiresAt;
  final bool revoked;

  /// True when this session is the one that sent the request, in other words
  /// the device the user is currently using.
  final bool currentDevice;

  DeviceSessionResponse({
    required this.id,
    required this.deviceName,
    required this.deviceType,
    required this.ipAddress,
    this.mapX,
    this.mapY,
    this.city,
    this.country,
    this.locationUpdatedAt,
    this.lastActiveAt,
    this.expiresAt,
    required this.revoked,
    this.currentDevice = false,
  });

  factory DeviceSessionResponse.fromJson(Map<String, dynamic> json) {
    return DeviceSessionResponse(
      id: json['id'] ?? '',
      deviceName: json['deviceName'] ?? '',
      deviceType: json['deviceType'] ?? '',
      ipAddress: json['ipAddress'] ?? '',
      mapX: _parseDouble(json['mapX']),
      mapY: _parseDouble(json['mapY']),
      city: json['city'],
      country: json['country'],
      locationUpdatedAt: DateTimeHelper.parseTimestamp(
        json['locationUpdatedAt'],
      ),
      lastActiveAt: DateTimeHelper.parseTimestamp(json['lastActiveAt']),
      expiresAt: DateTimeHelper.parseTimestamp(json['expiresAt']),
      revoked: json['revoked'] ?? false,
      currentDevice: json['currentDevice'] ?? false,
    );
  }

  /// True when the device reported a position that can be shown on a map.
  bool get hasLocation => mapX != null && mapY != null;

  /// "Phnom Penh, Cambodia" (falls back to the coordinates or a placeholder).
  String get locationLabel {
    final parts = <String>[
      if (city != null && city!.trim().isNotEmpty) city!.trim(),
      if (country != null && country!.trim().isNotEmpty) country!.trim(),
    ];
    if (parts.isEmpty) {
      return hasLocation
          ? '${mapX!.toStringAsFixed(4)}, ${mapY!.toStringAsFixed(4)}'
          : 'Location unknown';
    }
    return parts.join(', ');
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'deviceName': deviceName,
      'deviceType': deviceType,
      'ipAddress': ipAddress,
      'mapX': mapX,
      'mapY': mapY,
      'city': city,
      'country': country,
      'locationUpdatedAt': locationUpdatedAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(locationUpdatedAt!),
      'lastActiveAt': lastActiveAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(lastActiveAt!),
      'expiresAt': expiresAt == null
          ? null
          : DateTimeHelper.toUtcIso8601(expiresAt!),
      'revoked': revoked,
      'currentDevice': currentDevice,
    };
  }
}
