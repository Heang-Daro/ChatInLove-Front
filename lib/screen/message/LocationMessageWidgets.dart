import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../model/Response/LiveLocationSessionModel.dart';
import '../../provider/AuthProvider.dart';
import '../../provider/ConversationProvider.dart';
import '../../service/DeviceLocationService.dart';
import '../../util/DateTimeHelper.dart';

/// Guides the user directly to enable GPS / Location permission when missing.
/// Returns `true` if the user chose an action and we should retry location lookup.
Future<bool> promptEnableLocationIfNeeded(
  BuildContext context,
  LocationFailureReason reason,
) async {
  if (!context.mounted) return false;

  final String title;
  final String body;
  final String actionLabel;
  final bool opensLocationSettings;
  final bool opensAppSettings;

  switch (reason) {
    case LocationFailureReason.serviceDisabled:
      title = 'Turn On Location (GPS)';
      body = kIsWeb
          ? 'Location Services are turned off. Enable Location in your device/browser settings (e.g., iOS Settings > Privacy & Security > Location Services > Safari Websites), then tap Try Again.'
          : 'GPS / Location Services are turned off on this device. Open Location Settings to turn them on, then try sending your location again.';
      actionLabel = kIsWeb ? 'Try Again' : 'Open Location Settings';
      opensLocationSettings = !kIsWeb;
      opensAppSettings = false;
      break;
    case LocationFailureReason.permissionDeniedForever:
      title = 'Location Permission Required';
      body = kIsWeb
          ? 'Location access is blocked for this site. Enable Location permission in your browser/iOS Safari site settings, then reload or tap Try Again.'
          : 'Location permission was permanently denied. Open App Settings to allow Location access, then try again.';
      actionLabel = kIsWeb ? 'Try Again' : 'Open App Settings';
      opensLocationSettings = false;
      opensAppSettings = !kIsWeb;
      break;
    case LocationFailureReason.permissionDenied:
      title = 'Allow Location Access';
      body = 'In Love needs Location permission to share your current position.';
      actionLabel = 'Allow Location';
      opensLocationSettings = false;
      opensAppSettings = false;
      break;
    case LocationFailureReason.unavailable:
      title = 'Location Unavailable';
      body = kIsWeb
          ? 'Could not read your GPS position. Make sure Location Services are enabled for your browser/PWA.'
          : 'Could not determine your GPS position. Make sure Location Services are enabled and try again.';
      actionLabel = kIsWeb ? 'Try Again' : 'Location Settings';
      opensLocationSettings = !kIsWeb;
      opensAppSettings = false;
      break;
  }

  final actionTriggered = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          const Icon(Icons.location_on_rounded, color: Colors.pinkAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: Text(body, style: const TextStyle(fontSize: 13.5, height: 1.4)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
          onPressed: () async {
            if (opensLocationSettings) {
              await DeviceLocationService.openLocationSettings();
            } else if (opensAppSettings) {
              await DeviceLocationService.openAppSettings();
            }
            if (ctx.mounted) Navigator.of(ctx).pop(true);
          },
          child: Text(actionLabel),
        ),
      ],
    ),
  );

  return actionTriggered == true;
}

class LocationMessageData {
  final double latitude;
  final double longitude;
  final String label;

  const LocationMessageData({
    required this.latitude,
    required this.longitude,
    required this.label,
  });

  String get mapsUrl =>
      'https://maps.google.com/?q=${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';

  static final RegExp _urlRegex = RegExp(
    r'https?://(?:www\.)?(?:maps\.google\.com/\?q=|google\.com/maps/search/\?api=1&query=)(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );

  static String format({
    required double latitude,
    required double longitude,
    String? label,
  }) {
    final cleanLabel = (label ?? '').trim();
    final title = cleanLabel.isEmpty ? 'Shared Location' : cleanLabel;
    return '📍 $title\nhttps://maps.google.com/?q=${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';
  }

  static LocationMessageData? tryParse(String content) {
    final match = _urlRegex.firstMatch(content);
    if (match == null) return null;
    final lat = double.tryParse(match.group(1) ?? '');
    final lng = double.tryParse(match.group(2) ?? '');
    if (lat == null || lng == null) return null;

    final prefix = content.substring(0, match.start).trim();
    var label = prefix.replaceFirst(RegExp(r'^📍\s*'), '').trim();
    if (label.isEmpty) {
      label = 'Shared Location';
    }
    return LocationMessageData(latitude: lat, longitude: lng, label: label);
  }
}

class LocationMessageCard extends StatelessWidget {
  final LocationMessageData data;
  final bool isMe;
  final DateTime? createdAt;
  final bool isRead;

  const LocationMessageCard({
    super.key,
    required this.data,
    required this.isMe,
    this.createdAt,
    this.isRead = false,
  });

  Future<void> _openInMaps(BuildContext context) async {
    final uri = Uri.parse(data.mapsUrl);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open maps application')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final point = LatLng(data.latitude, data.longitude);
    final timeString = DateTimeHelper.formatTime(createdAt);

    return GestureDetector(
      onTap: () => _openInMaps(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 250,
          height: 196,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AbsorbPointer(
                child: FlutterMap(
                  key: ValueKey(
                    'loc-${data.latitude.toStringAsFixed(5)}-${data.longitude.toStringAsFixed(5)}',
                  ),
                  options: MapOptions(
                    initialCenter: point,
                    initialZoom: 15.2,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.none,
                    ),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.love_in_chat',
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: point,
                          width: 44,
                          height: 44,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.pinkAccent.withValues(alpha: 0.22),
                            ),
                            child: Center(
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.pinkAccent,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.25,
                                      ),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Subtle top-right Maps badge
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.52),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.near_me_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Maps',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom gradient scrim + place title + time/read pill (matches ImageMessageBubble)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 26, 8, 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        size: 16,
                        color: Colors.pinkAccent,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              data.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                            const Text(
                              'Tap to view location',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              timeString,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                            if (isMe) ...[
                              const SizedBox(width: 4),
                              Icon(
                                isRead
                                    ? Icons.done_all_rounded
                                    : Icons.done_rounded,
                                size: 13,
                                color: isRead
                                    ? const Color(0xFF7DD3FC)
                                    : Colors.white70,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LocationPickerPage extends StatefulWidget {
  const LocationPickerPage({super.key});

  @override
  State<LocationPickerPage> createState() => _LocationPickerPageState();
}

class _LocationPickerPageState extends State<LocationPickerPage> {
  final MapController _mapController = MapController();
  LatLng _selectedPoint = const LatLng(11.5564, 104.9282);
  String _addressLabel = 'Pinned Location';
  bool _isLocating = true;

  @override
  void initState() {
    super.initState();
    _locateMe();
  }

  Future<void> _locateMe({bool allowPrompt = true}) async {
    setState(() => _isLocating = true);
    final outcome = await DeviceLocationService.requestLocationWithStatus(
      askPermission: true,
    );
    if (!mounted) return;
    final loc = outcome.location;
    if (loc != null && loc.mapX != null && loc.mapY != null) {
      final next = LatLng(loc.mapX!, loc.mapY!);
      final labelParts = [
        loc.city,
        loc.country,
      ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();
      setState(() {
        _selectedPoint = next;
        _addressLabel = labelParts.isNotEmpty
            ? labelParts.join(', ')
            : 'Current Location';
        _isLocating = false;
      });
      _mapController.move(next, 16);
      _updateLabelForPoint(next);
    } else {
      setState(() {
        _addressLabel = 'Pinned Location';
        _isLocating = false;
      });
      if (allowPrompt && outcome.failureReason != null) {
        final retry = await promptEnableLocationIfNeeded(
          context,
          outcome.failureReason!,
        );
        if (retry && mounted) {
          unawaited(_locateMe(allowPrompt: false));
        }
      }
    }
  }

  Future<void> _updateLabelForPoint(LatLng point) async {
    try {
      final placemarks = await Geocoding().placemarkFromCoordinates(
        point.latitude,
        point.longitude,
      );
      if (!mounted || placemarks.isEmpty) return;
      final place = placemarks.first;
      final parts = [
        place.street,
        place.locality ?? place.subAdministrativeArea,
        place.country,
      ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();
      if (parts.isNotEmpty) {
        setState(() => _addressLabel = parts.join(', '));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pick Location'),
        backgroundColor: Colors.pinkAccent,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedPoint,
              initialZoom: 15,
              onTap: (_, point) {
                setState(() {
                  _selectedPoint = point;
                  _addressLabel =
                      '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
                });
                _mapController.move(point, _mapController.camera.zoom);
                _updateLabelForPoint(point);
              },
              onMapEvent: (event) {
                if (event is MapEventMoveEnd) {
                  final center = _mapController.camera.center;
                  setState(() {
                    _selectedPoint = center;
                    _addressLabel =
                        '${center.latitude.toStringAsFixed(5)}, ${center.longitude.toStringAsFixed(5)}';
                  });
                  _updateLabelForPoint(center);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.love_in_chat',
              ),
            ],
          ),

          // Fixed Center Pin
          const IgnorePointer(
            child: Center(
              child: Padding(
                padding: EdgeInsets.only(bottom: 34),
                child: Icon(
                  Icons.location_on_rounded,
                  color: Colors.pinkAccent,
                  size: 46,
                ),
              ),
            ),
          ),

          // Recenter FAB
          Positioned(
            right: 16,
            bottom: 164,
            child: FloatingActionButton.small(
              backgroundColor: isDark ? const Color(0xFF282328) : Colors.white,
              foregroundColor: Colors.pinkAccent,
              onPressed: _isLocating ? null : _locateMe,
              child: _isLocating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.pinkAccent,
                      ),
                    )
                  : const Icon(Icons.my_location_rounded),
            ),
          ),

          // Bottom Send Card
          Positioned(
            left: 14,
            right: 14,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(18),
                color: Theme.of(context).cardColor,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_rounded,
                            color: Colors.pinkAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _addressLabel,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_selectedPoint.latitude.toStringAsFixed(5)}, ${_selectedPoint.longitude.toStringAsFixed(5)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.pinkAccent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(
                              context,
                              LocationMessageData(
                                latitude: _selectedPoint.latitude,
                                longitude: _selectedPoint.longitude,
                                label: _addressLabel,
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          label: const Text(
                            'Send This Location',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRemainingLive(DateTime? expiresAt) {
  if (expiresAt == null) return 'Live';
  final diff = expiresAt.difference(DateTime.now());
  if (diff <= Duration.zero) return 'Ended';
  if (diff.inMinutes < 1) return '<1m left';
  if (diff.inHours >= 1) {
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    return m > 0 ? '${h}h ${m}m left' : '${h}h left';
  }
  return '${diff.inMinutes}m left';
}

String _formatLastUpdated(DateTime? updatedAt) {
  if (updatedAt == null) return 'Updated just now';
  final diff = DateTime.now().difference(updatedAt);
  if (diff.inSeconds < 15) return 'Updated just now';
  if (diff.inMinutes < 1) return 'Updated ${diff.inSeconds}s ago';
  if (diff.inHours < 1) return 'Updated ${diff.inMinutes}m ago';
  return 'Updated ${diff.inHours}h ago';
}

class LiveLocationMessageCard extends StatefulWidget {
  final LiveLocationSessionData initialData;
  final bool isMe;
  final DateTime? createdAt;
  final bool isRead;

  const LiveLocationMessageCard({
    super.key,
    required this.initialData,
    required this.isMe,
    this.createdAt,
    this.isRead = false,
  });

  @override
  State<LiveLocationMessageCard> createState() =>
      _LiveLocationMessageCardState();
}

class _LiveLocationMessageCardState extends State<LiveLocationMessageCard> {
  final MapController _miniMapController = MapController();
  Timer? _ticker;
  double? _lastLat;
  double? _lastLng;

  @override
  void initState() {
    super.initState();
    _lastLat = widget.initialData.latitude;
    _lastLng = widget.initialData.longitude;
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final convoProvider = context.watch<ConversationProvider>();
    final live = widget.initialData.sessionId.isNotEmpty
        ? convoProvider.liveLocationBySession(
            widget.initialData.conversationId,
            widget.initialData.sessionId,
          )
        : null;
    final effective = live ?? widget.initialData;
    final isActive = effective.isActive;
    final point = LatLng(effective.latitude, effective.longitude);
    final timeString = DateTimeHelper.formatTime(widget.createdAt);

    if (_lastLat != effective.latitude || _lastLng != effective.longitude) {
      _lastLat = effective.latitude;
      _lastLng = effective.longitude;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _miniMapController.move(point, 15.2);
        } catch (_) {}
      });
    }

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => LiveLocationMapPage(
              conversationId: effective.conversationId,
              focusSessionId: effective.sessionId,
              fallbackSession: effective,
            ),
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 250,
          height: 196,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AbsorbPointer(
                child: ColorFiltered(
                  colorFilter: isActive
                      ? const ColorFilter.mode(
                          Colors.transparent,
                          BlendMode.dst,
                        )
                      : ColorFilter.mode(
                          Colors.black.withValues(alpha: 0.25),
                          BlendMode.darken,
                        ),
                  child: FlutterMap(
                    mapController: _miniMapController,
                    options: MapOptions(
                      initialCenter: point,
                      initialZoom: 15.2,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.none,
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.love_in_chat',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: point,
                            width: 48,
                            height: 48,
                            child: _LivePinMarker(isActive: isActive),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Top status & countdown badges
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isActive
                            ? const Color(0xFF16A34A)
                            : Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isActive
                                ? Icons.circle
                                : Icons.location_off_rounded,
                            size: isActive ? 8 : 11,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isActive ? 'LIVE' : 'ENDED',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _formatRemainingLive(effective.expiresAt),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Bottom scrim + status + time/ticks
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 26, 8, 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.76),
                      ],
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Icon(
                        Icons.share_location_rounded,
                        size: 16,
                        color: isActive
                            ? const Color(0xFF4ADE80)
                            : Colors.white70,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              effective.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                            Text(
                              isActive
                                  ? '${_formatLastUpdated(effective.lastUpdatedAt)} • Tap to view'
                                  : 'Live location ended',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              timeString,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                            if (widget.isMe) ...[
                              const SizedBox(width: 4),
                              Icon(
                                widget.isRead
                                    ? Icons.done_all_rounded
                                    : Icons.done_rounded,
                                size: 13,
                                color: widget.isRead
                                    ? const Color(0xFF7DD3FC)
                                    : Colors.white70,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LivePinMarker extends StatelessWidget {
  final bool isActive;
  const _LivePinMarker({required this.isActive});

  @override
  Widget build(BuildContext context) {
    final pinColor = isActive ? const Color(0xFF16A34A) : Colors.grey.shade600;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: pinColor.withValues(alpha: 0.24),
      ),
      child: Center(
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pinColor,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 6,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ActiveLiveLocationBanner extends StatefulWidget {
  final String conversationId;

  const ActiveLiveLocationBanner({super.key, required this.conversationId});

  @override
  State<ActiveLiveLocationBanner> createState() =>
      _ActiveLiveLocationBannerState();
}

class _ActiveLiveLocationBannerState extends State<ActiveLiveLocationBanner> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final convoProvider = context.watch<ConversationProvider>();
    final auth = context.read<AuthProvider>();
    final myId = auth.currentUserId?.trim() ?? '';
    final activeList = convoProvider.activeLiveLocationsFor(
      widget.conversationId,
    );
    if (activeList.isEmpty) return const SizedBox.shrink();

    final primary = activeList.first;
    final mine = activeList.where((s) => s.userId == myId).firstOrNull;

    final title = activeList.length > 1
        ? '${activeList.length} people sharing live location'
        : (primary.userId == myId
              ? 'You are sharing live location'
              : '${primary.username ?? 'Someone'} is sharing live location');

    return Material(
      color: isDark
          ? const Color(0xFF19261E).withValues(alpha: 0.95)
          : const Color(0xFFECFDF3).withValues(alpha: 0.96),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => LiveLocationMapPage(
                conversationId: widget.conversationId,
                focusSessionId: primary.sessionId,
                fallbackSession: primary,
              ),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark ? Colors.white10 : Colors.green.shade100,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  color: Color(0xFF16A34A),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.green.shade200
                            : Colors.green.shade900,
                      ),
                    ),
                    Text(
                      '${_formatRemainingLive(primary.expiresAt)} • Tap to view map',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? Colors.green.shade300.withValues(alpha: 0.8)
                            : Colors.green.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              if (mine != null)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () async {
                    await convoProvider.stopLiveLocation(
                      auth,
                      widget.conversationId,
                      mine.sessionId,
                    );
                  },
                  child: const Text(
                    'Stop',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  color: isDark ? Colors.green.shade200 : Colors.green.shade700,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class LiveLocationMapPage extends StatefulWidget {
  final String conversationId;
  final String focusSessionId;
  final LiveLocationSessionData fallbackSession;

  const LiveLocationMapPage({
    super.key,
    required this.conversationId,
    required this.focusSessionId,
    required this.fallbackSession,
  });

  @override
  State<LiveLocationMapPage> createState() => _LiveLocationMapPageState();
}

class _LiveLocationMapPageState extends State<LiveLocationMapPage> {
  final MapController _mapController = MapController();
  Timer? _ticker;
  bool _followTarget = true;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final myId = auth.currentUserId?.trim() ?? '';
    final convoProvider = context.watch<ConversationProvider>();

    final tracked =
        convoProvider.liveLocationBySession(
          widget.conversationId,
          widget.focusSessionId,
        ) ??
        widget.fallbackSession;
    final activeList = convoProvider.activeLiveLocationsFor(
      widget.conversationId,
    );
    final markersToShow = activeList.isNotEmpty ? activeList : [tracked];
    final targetPoint = LatLng(tracked.latitude, tracked.longitude);

    if (_followTarget) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(targetPoint, _mapController.camera.zoom);
        } catch (_) {}
      });
    }

    final isMine = tracked.userId == myId;
    final isActive = tracked.isActive;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isMine
              ? 'Your Live Location'
              : '${tracked.username ?? 'Live'} Location',
        ),
        backgroundColor: Colors.pinkAccent,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Open in Google Maps',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () async {
              final uri = Uri.parse(
                'https://maps.google.com/?q=${tracked.latitude.toStringAsFixed(6)},${tracked.longitude.toStringAsFixed(6)}',
              );
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: targetPoint,
              initialZoom: 16,
              onMapEvent: (event) {
                if (event is MapEventMoveStart &&
                    event.source != MapEventSource.mapController) {
                  if (_followTarget) {
                    setState(() => _followTarget = false);
                  }
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.love_in_chat',
              ),
              MarkerLayer(
                markers: [
                  for (final s in markersToShow)
                    Marker(
                      point: LatLng(s.latitude, s.longitude),
                      width: 64,
                      height: 64,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LivePinMarker(isActive: s.isActive),
                          if ((s.username ?? '').isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                s.userId == myId ? 'You' : s.username!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),

          Positioned(
            right: 16,
            bottom: isMine && isActive ? 172 : 122,
            child: FloatingActionButton.small(
              backgroundColor: Theme.of(context).cardColor,
              foregroundColor:
                  _followTarget ? Colors.green : Colors.pinkAccent,
              onPressed: () {
                setState(() => _followTarget = true);
                _mapController.move(targetPoint, 16);
              },
              child: const Icon(Icons.my_location_rounded),
            ),
          ),

          Positioned(
            left: 14,
            right: 14,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(18),
                color: Theme.of(context).cardColor,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isActive
                                ? Icons.share_location_rounded
                                : Icons.location_off_rounded,
                            color: isActive
                                ? const Color(0xFF16A34A)
                                : Colors.grey,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tracked.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? Colors.green.withValues(alpha: 0.14)
                                  : Colors.grey.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              isActive
                                  ? _formatRemainingLive(tracked.expiresAt)
                                  : tracked.status,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: isActive
                                    ? const Color(0xFF16A34A)
                                    : Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_formatLastUpdated(tracked.lastUpdatedAt)} • ${tracked.latitude.toStringAsFixed(5)}, ${tracked.longitude.toStringAsFixed(5)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                      if (isMine && isActive) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _stopping
                                ? null
                                : () async {
                                    setState(() => _stopping = true);
                                    await convoProvider.stopLiveLocation(
                                      auth,
                                      widget.conversationId,
                                      tracked.sessionId,
                                    );
                                    if (mounted) {
                                      setState(() => _stopping = false);
                                    }
                                  },
                            icon: _stopping
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.stop_circle_outlined,
                                    color: Colors.white,
                                  ),
                            label: const Text(
                              'Stop Sharing Live Location',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
