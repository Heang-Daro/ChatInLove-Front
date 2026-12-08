import 'dart:async';

class CallRegistryEntry {
  final String callSessionId;
  final String conversationId;
  final String fromUserId;
  final String callerName;
  final bool isGroup;
  final bool isVideo;
  final bool isCallWaiting;
  Map<String, dynamic> mergedPayload;
  DateTime receivedAt;
  bool isScreenShown;
  bool isAccepted;
  bool isRejected;

  CallRegistryEntry({
    required this.callSessionId,
    required this.conversationId,
    required this.fromUserId,
    required this.callerName,
    required this.isGroup,
    required this.isVideo,
    required this.isCallWaiting,
    required this.mergedPayload,
    required this.receivedAt,
    this.isScreenShown = false,
    this.isAccepted = false,
    this.isRejected = false,
  });

  bool get hasSdp =>
      mergedPayload.containsKey('sdp') && mergedPayload['sdp'] != null;
}

class CallRegistry {
  static final CallRegistry _instance = CallRegistry._internal();
  factory CallRegistry() => _instance;
  CallRegistry._internal();

  final Map<String, CallRegistryEntry> _entries = {};
  final Map<String, DateTime> _recentlyCancelledIds = {};
  Timer? _cleanupTimer;

  static const Duration defaultTtl = Duration(seconds: 60);
  static const Duration _cancelledTtl = Duration(seconds: 20);

  Map<String, dynamic> _deepNormalizeMap(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      return raw.map((k, v) => MapEntry(k, _normalizeValue(v)));
    }
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), _normalizeValue(v)));
    }
    return <String, dynamic>{};
  }

  dynamic _normalizeValue(dynamic value) {
    if (value is Map) return _deepNormalizeMap(value);
    if (value is List) return value.map(_normalizeValue).toList();
    return value;
  }

  String extractSessionId(Map<String, dynamic> data) {
    final norm = _deepNormalizeMap(data);
    final sid = norm['callSessionId']?.toString() ??
        norm['callId']?.toString() ??
        norm['conversationId']?.toString() ??
        '';
    return sid.trim();
  }

  /// Registers or merges an incoming call payload.
  /// Returns `(entry, isNewScreenNeeded)`.
  ({CallRegistryEntry entry, bool isNewScreenNeeded}) registerOrMerge(
      Map<String, dynamic> rawPayload) {
    _startCleanupTimerIfNeeded();

    final payload = _deepNormalizeMap(rawPayload);
    final sessionId = extractSessionId(payload);

    if (sessionId.isNotEmpty && isRecentlyCancelled(sessionId)) {
      final cancelledEntry = CallRegistryEntry(
        callSessionId: sessionId,
        conversationId: payload['conversationId']?.toString() ?? '',
        fromUserId:
            (payload['fromUserId'] ?? payload['callerUserId'])?.toString() ??
                '',
        callerName: payload['callerName']?.toString() ?? 'Caller',
        isGroup: payload['isGroup'] == true ||
            payload['type']?.toString() == 'GROUP_CALL_STARTED',
        isVideo: payload['callType']?.toString().toUpperCase() == 'VIDEO' ||
            payload['isVideo'] == true,
        isCallWaiting: payload['isCallWaiting'] == true ||
            payload['isCallWaiting']?.toString() == 'true',
        mergedPayload: payload,
        receivedAt: DateTime.now(),
        isRejected: true,
      );
      return (entry: cancelledEntry, isNewScreenNeeded: false);
    }

    if (sessionId.isEmpty) {
      final fallbackEntry = CallRegistryEntry(
        callSessionId: '',
        conversationId: payload['conversationId']?.toString() ?? '',
        fromUserId: (payload['fromUserId'] ?? payload['callerUserId'])?.toString() ?? '',
        callerName: payload['callerName']?.toString() ?? 'Caller',
        isGroup: payload['isGroup'] == true || payload['type']?.toString() == 'GROUP_CALL_STARTED',
        isVideo: payload['callType']?.toString().toUpperCase() == 'VIDEO' || payload['isVideo'] == true,
        isCallWaiting: payload['isCallWaiting'] == true || payload['isCallWaiting']?.toString() == 'true',
        mergedPayload: payload,
        receivedAt: DateTime.now(),
      );
      return (entry: fallbackEntry, isNewScreenNeeded: true);
    }

    final existing = _entries[sessionId] ?? _findDuplicateEntry(payload);
    if (existing != null) {
      // The same call may arrive under a different id (conversationId vs the
      // real server session id, or a ring-retry): alias it so later signals
      // for either id map to this single entry instead of opening a 2nd screen.
      _entries.putIfAbsent(sessionId, () => existing);
      // Merge payload fields
      payload.forEach((key, value) {
        if (value != null && value.toString().isNotEmpty) {
          existing.mergedPayload[key] = value;
        }
      });

      // Prefer complete SDP payload
      if (rawPayload.containsKey('sdp') && rawPayload['sdp'] != null) {
        existing.mergedPayload['sdp'] = rawPayload['sdp'];
      }

      final shouldShow = !existing.isScreenShown &&
          !existing.isAccepted &&
          !existing.isRejected;
      if (shouldShow) {
        existing.isScreenShown = true;
      }
      return (entry: existing, isNewScreenNeeded: shouldShow);
    }

    // New entry
    final fromId = (payload['fromUserId'] ?? payload['callerUserId'])?.toString() ?? '';
    final conversationId = payload['conversationId']?.toString() ?? '';
    final callerName = payload['callerName']?.toString() ?? fromId;
    final isGroup = payload['isGroup'] == true ||
        payload['type']?.toString() == 'GROUP_CALL_STARTED';
    final isVideo = payload['callType']?.toString().toUpperCase() == 'VIDEO' ||
        payload['isVideo'] == true;
    final isCallWaiting = payload['isCallWaiting'] == true ||
        payload['isCallWaiting']?.toString() == 'true';

    final newEntry = CallRegistryEntry(
      callSessionId: sessionId,
      conversationId: conversationId,
      fromUserId: fromId,
      callerName: callerName,
      isGroup: isGroup,
      isVideo: isVideo,
      isCallWaiting: isCallWaiting,
      mergedPayload: payload,
      receivedAt: DateTime.now(),
      isScreenShown: true,
    );

    _entries[sessionId] = newEntry;
    return (entry: newEntry, isNewScreenNeeded: true);
  }

  CallRegistryEntry? get(String sessionId) => _entries[sessionId];

  /// Finds an already-registered ringing call from the same caller in the same
  /// conversation (1-to-1 or group), regardless of which session id it carries.
  CallRegistryEntry? _findDuplicateEntry(Map<String, dynamic> payload) {
    final convId = payload['conversationId']?.toString() ?? '';
    final fromId =
        (payload['fromUserId'] ?? payload['callerUserId'])?.toString() ?? '';
    if (convId.isEmpty || fromId.isEmpty) return null;
    for (final e in _entries.values) {
      if (e.conversationId == convId &&
          e.fromUserId == fromId &&
          !e.isAccepted &&
          !e.isRejected) {
        return e;
      }
    }
    return null;
  }

  bool markAccepted(String sessionId) {
    final entry = _entries[sessionId];
    if (entry != null) {
      if (entry.isAccepted) return false; // Already accepted
      entry.isAccepted = true;
      return true;
    }
    return true;
  }

  bool markRejected(String sessionId) {
    final entry = _entries[sessionId];
    if (entry != null) {
      entry.isRejected = true;
      if (entry.callSessionId.isNotEmpty &&
          entry.callSessionId != entry.conversationId) {
        _recentlyCancelledIds[entry.callSessionId] = DateTime.now();
      }
    }
    remove(sessionId);
    return true;
  }

  /// Remembers a server-assigned session ID as cancelled for [_cancelledTtl]
  /// so delayed duplicate FCM/STOMP offers for the cancelled session do not
  /// re-open the incoming call screen.
  void markSessionCancelled(String sessionId, {String? conversationId}) {
    final sid = sessionId.trim();
    if (sid.isEmpty || (conversationId != null && sid == conversationId.trim())) {
      return;
    }
    _startCleanupTimerIfNeeded();
    _recentlyCancelledIds[sid] = DateTime.now();
    remove(sid);
  }

  bool isRecentlyCancelled(String sessionId) {
    final sid = sessionId.trim();
    if (sid.isEmpty) return false;
    final ts = _recentlyCancelledIds[sid];
    if (ts == null) return false;
    if (DateTime.now().difference(ts) > _cancelledTtl) {
      _recentlyCancelledIds.remove(sid);
      return false;
    }
    return true;
  }

  void remove(String sessionId) {
    if (sessionId.isEmpty) return;
    final entry = _entries.remove(sessionId);
    if (entry != null) {
      // Drop every alias that points to the same call.
      _entries.removeWhere((_, v) => identical(v, entry));
    }
  }

  void clear() {
    _entries.clear();
    _recentlyCancelledIds.clear();
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }

  void _startCleanupTimerIfNeeded() {
    _cleanupTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      final now = DateTime.now();
      _entries.removeWhere(
          (_, entry) => now.difference(entry.receivedAt) > defaultTtl);
      _recentlyCancelledIds
          .removeWhere((_, ts) => now.difference(ts) > _cancelledTtl);
      if (_entries.isEmpty && _recentlyCancelledIds.isEmpty) {
        _cleanupTimer?.cancel();
        _cleanupTimer = null;
      }
    });
  }
}
