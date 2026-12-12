import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_frame.dart';

import '../provider/AuthProvider.dart';
import '../service/CallDeviceIdentity.dart';
import '../service/E2eeService.dart';
import '../service/IE2eeService.dart';

class E2eeKeySyncController extends ChangeNotifier {
  final IE2eeService _e2eeService;

  E2eeKeySyncController({IE2eeService? e2eeService})
      : _e2eeService = e2eeService ?? E2eeService.instance;
  DateTime? _lastIncomingKeySyncPromptAt;
  KeySyncApprovalRequest? _pendingKeySyncRequest;
  String? _ownKeySyncFingerprint;
  bool _retryingPendingDecrypt = false;
  final Set<String> _decryptingMessageIds = {};
  final Set<String> _failedDecryptMessageIds = {};
  bool _hasMissingServerE2eeKey = false;
  bool _e2eeKeySyncInProgress = false;
  bool _e2eeKeyStorageError = false;
  int _sessionEpoch = 0;

  Future<bool> Function(KeySyncApprovalRequest request)?
      onKeySyncApprovalRequested;

  @visibleForTesting
  void Function(String userId, Map<String, dynamic> payload)?
      debugKeySyncSignalObserver;

  @visibleForTesting
  Duration debugKeySyncRequestTtl = const Duration(minutes: 2);

  @visibleForTesting
  Duration debugKeySyncPromptCooldown = const Duration(minutes: 1);

  bool isMessageDecrypting(String messageId) =>
      _decryptingMessageIds.contains(messageId);
  bool isMessageDecryptionFailed(String messageId) =>
      _failedDecryptMessageIds.contains(messageId);
  bool get hasMissingServerE2eeKey => _hasMissingServerE2eeKey;
  bool get e2eeKeySyncInProgress => _e2eeKeySyncInProgress;
  bool get e2eeKeyStorageError => _e2eeKeyStorageError;
  String? get ownKeySyncFingerprint => _ownKeySyncFingerprint;
  bool get retryingPendingDecrypt => _retryingPendingDecrypt;
  Set<String> get decryptingMessageIds => _decryptingMessageIds;
  Set<String> get failedDecryptMessageIds => _failedDecryptMessageIds;

  set retryingPendingDecrypt(bool value) {
    _retryingPendingDecrypt = value;
    notifyListeners();
  }

  int get sessionEpoch => _sessionEpoch;

  KeySyncApprovalRequest? get pendingKeySyncRequest {
    final req = _pendingKeySyncRequest;
    if (req != null && req.isExpired) {
      _pendingKeySyncRequest = null;
      return null;
    }
    return req;
  }

  @visibleForTesting
  void debugSeedPendingKeySyncRequest(KeySyncApprovalRequest? request) {
    _pendingKeySyncRequest = request;
    notifyListeners();
  }

  void setE2eeKeyStorageError(E2eeKeyStorageException error) {
    _e2eeKeyStorageError = true;
    notifyListeners();
  }

  void clearE2eeKeyStorageError() {
    _e2eeKeyStorageError = false;
    notifyListeners();
  }

  String? _validCacheUserId(AuthProvider authProvider) {
    final id = authProvider.currentUserId?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<bool> refreshMissingServerKeyStatus(
    AuthProvider authProvider, {
    bool forceRefresh = false,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    final epoch = _sessionEpoch;
    try {
      final status = await _e2eeService.getServerKeySyncStatus(
        authProvider,
        forceRefresh: forceRefresh,
      );
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return false;
      }
      if (_hasMissingServerE2eeKey != status.hasMissingServerKey) {
        _hasMissingServerE2eeKey = status.hasMissingServerKey;
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> retryE2eeKeyStorage(
    AuthProvider authProvider, {
    required Future<void> Function() onStorageRestored,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    _e2eeService.clearMemoryCaches();
    try {
      await _e2eeService.ensureIdentityKeyUploaded(authProvider);
      if (_validCacheUserId(authProvider) != expectedUserId) return false;
      _e2eeKeyStorageError = false;
      await refreshMissingServerKeyStatus(authProvider, forceRefresh: true);
      notifyListeners();
      await onStorageRestored();
      return true;
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return false;
    }
  }

  Future<String?> loadOwnKeySyncFingerprint(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return null;
    try {
      final fp = await _e2eeService.getOwnPublicKeyFingerprint(
        authProvider,
      );
      if (_validCacheUserId(authProvider) == expectedUserId &&
          fp != _ownKeySyncFingerprint) {
        _ownKeySyncFingerprint = fp;
        notifyListeners();
      }
      return fp;
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return null;
    }
  }

  Future<void> initE2eeKeySync(AuthProvider authProvider) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;
    await CallDeviceIdentity.getOrCreate();
    try {
      await _e2eeService.ensureIdentityKeyUploaded(authProvider);
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return;
    }
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    _ownKeySyncFingerprint =
        await _e2eeService.getOwnPublicKeyFingerprint(authProvider);
    final missingChanged = await refreshMissingServerKeyStatus(authProvider);
    if (missingChanged || _ownKeySyncFingerprint != null) {
      notifyListeners();
    }
  }

  String _resolveDeviceLabel() {
    if (kIsWeb) return 'Web browser';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android device';
      case TargetPlatform.iOS:
        return 'iOS device';
      case TargetPlatform.macOS:
        return 'macOS device';
      case TargetPlatform.windows:
        return 'Windows device';
      case TargetPlatform.linux:
        return 'Linux device';
      case TargetPlatform.fuchsia:
        return 'Fuchsia device';
    }
  }

  void sendKeySyncSignal(
    String userId,
    Map<String, dynamic> payload,
    void Function(String userId, Map<String, dynamic> payload) sendSignal,
  ) {
    debugKeySyncSignalObserver?.call(userId, payload);
    sendSignal(userId, payload);
  }

  Future<void> requestE2eeKeySyncIfAllowed(
    AuthProvider authProvider,
    void Function(String userId, Map<String, dynamic> payload) sendSignal, {
    bool force = false,
  }) async {
    if (!force) return;
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return;

    final epoch = _sessionEpoch;
    final deviceId = await CallDeviceIdentity.getOrCreate();
    final fp = await _e2eeService.getOwnPublicKeyFingerprint(
      authProvider,
    );
    if (fp != null && _validCacheUserId(authProvider) == expectedUserId) {
      _ownKeySyncFingerprint = fp;
      notifyListeners();
    }
    final req = await _e2eeService.buildKeySyncRequest(
      authProvider,
      deviceId: deviceId,
      deviceName: _resolveDeviceLabel(),
    );
    if (req == null ||
        epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return;
    }
    sendKeySyncSignal(expectedUserId, req, sendSignal);
  }

  Future<bool> approvePendingKeySyncRequest(
    AuthProvider authProvider,
    void Function(String userId, Map<String, dynamic> payload) sendSignal, {
    KeySyncApprovalRequest? request,
  }) async {
    final target = request ?? _pendingKeySyncRequest;
    final expectedUserId = _validCacheUserId(authProvider);
    if (target == null || expectedUserId == null) return false;
    if (target.isExpired || target.requesterUserId != expectedUserId) {
      if (_pendingKeySyncRequest == target) {
        _pendingKeySyncRequest = null;
        notifyListeners();
      }
      return false;
    }
    final epoch = _sessionEpoch;
    final deviceId = await CallDeviceIdentity.getOrCreate();
    if (epoch != _sessionEpoch ||
        _validCacheUserId(authProvider) != expectedUserId) {
      return false;
    }
    try {
      final bundle = await _e2eeService.approveAndBuildKeySyncBundle(
        authProvider,
        request: target,
        myDeviceId: deviceId,
      );
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId ||
          target.isExpired ||
          bundle == null) {
        return false;
      }
      sendKeySyncSignal(expectedUserId, bundle, sendSignal);
      if (_pendingKeySyncRequest == target) {
        _pendingKeySyncRequest = null;
        notifyListeners();
      }
      return true;
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return false;
    }
  }

  void denyPendingKeySyncRequest({KeySyncApprovalRequest? request}) {
    if (request == null || _pendingKeySyncRequest == request) {
      _pendingKeySyncRequest = null;
      notifyListeners();
    }
  }

  Future<void> handleKeySyncFrame(
    StompFrame frame,
    AuthProvider? authProvider,
    void Function(String userId, Map<String, dynamic> payload) sendSignal, {
    Future<void> Function()? onKeysImported,
  }) async {
    final body = frame.body;
    if (body == null || body.isEmpty) return;

    Map<String, dynamic> decoded;
    try {
      final raw = jsonDecode(body);
      if (raw is! Map) return;
      decoded = Map<String, dynamic>.from(raw);
    } catch (_) {
      return;
    }

    final type = decoded['type']?.toString().toUpperCase() ?? '';
    if (type != 'E2EE_KEY_SYNC_REQUEST' && type != 'E2EE_KEY_SYNC_BUNDLE') {
      return;
    }

    final auth = authProvider;
    if (auth == null) return;
    final expectedUserId = _validCacheUserId(auth);
    if (expectedUserId == null) return;
    final epoch = _sessionEpoch;

    final deviceId = await CallDeviceIdentity.getOrCreate();
    if (epoch != _sessionEpoch || _validCacheUserId(auth) != expectedUserId) {
      return;
    }

    if (type == 'E2EE_KEY_SYNC_REQUEST') {
      final req = await _e2eeService.parseKeySyncRequest(
        auth,
        decoded,
        myDeviceId: deviceId,
        ttl: debugKeySyncRequestTtl,
      );
      if (req == null ||
          epoch != _sessionEpoch ||
          _validCacheUserId(auth) != expectedUserId) {
        return;
      }

      final now = DateTime.now();
      if (_lastIncomingKeySyncPromptAt != null &&
          now.difference(_lastIncomingKeySyncPromptAt!) <
              debugKeySyncPromptCooldown) {
        return;
      }
      _lastIncomingKeySyncPromptAt = now;
      _pendingKeySyncRequest = req;
      notifyListeners();

      final handler = onKeySyncApprovalRequested;
      if (handler != null) {
        bool approved = false;
        try {
          approved = await handler(req);
        } catch (_) {
          approved = false;
        }
        if (epoch != _sessionEpoch ||
            _validCacheUserId(auth) != expectedUserId) {
          return;
        }
        if (approved && !req.isExpired) {
          await approvePendingKeySyncRequest(auth, sendSignal, request: req);
        } else {
          denyPendingKeySyncRequest(request: req);
        }
      }
      return;
    }

    final ({bool keysImported, Map<String, dynamic>? replyPayload}) result;
    try {
      result = await _e2eeService.handleKeySyncSignal(
        auth,
        decoded,
        myDeviceId: deviceId,
      );
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return;
    }
    if (epoch != _sessionEpoch || _validCacheUserId(auth) != expectedUserId) {
      return;
    }

    final reply = result.replyPayload;
    if (reply != null) {
      sendKeySyncSignal(expectedUserId, reply, sendSignal);
    }
    if (result.keysImported) {
      await refreshMissingServerKeyStatus(auth, forceRefresh: true);
      if (onKeysImported != null) {
        await onKeysImported();
      }
    }
  }

  Future<bool> retryDecryptMessage(
    AuthProvider authProvider,
    void Function(String userId, Map<String, dynamic> payload) sendSignal, {
    String? messageId,
    bool requestKeySync = true,
    required Future<void> Function() retryPendingDecrypt,
    required bool Function(String id) isMessageDecrypted,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    final epoch = _sessionEpoch;
    _e2eeKeySyncInProgress = true;
    if (messageId != null && messageId.isNotEmpty) {
      _failedDecryptMessageIds.remove(messageId);
      _decryptingMessageIds.add(messageId);
    }
    notifyListeners();

    try {
      await _e2eeService.ensureIdentityKeyUploaded(authProvider);
      if (requestKeySync) {
        await requestE2eeKeySyncIfAllowed(authProvider, sendSignal, force: true);
      }
      await retryPendingDecrypt();
      await refreshMissingServerKeyStatus(authProvider, forceRefresh: true);
      if (epoch != _sessionEpoch ||
          _validCacheUserId(authProvider) != expectedUserId) {
        return false;
      }
      if (messageId == null || messageId.isEmpty) {
        return true;
      }
      return isMessageDecrypted(messageId);
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return false;
    } finally {
      if (messageId != null && messageId.isNotEmpty) {
        _decryptingMessageIds.remove(messageId);
      }
      _e2eeKeySyncInProgress = false;
      notifyListeners();
    }
  }

  Future<bool> activateCurrentDeviceE2eeKey(
    AuthProvider authProvider, {
    required Future<void> Function() retryPendingDecrypt,
  }) async {
    final expectedUserId = _validCacheUserId(authProvider);
    if (expectedUserId == null) return false;
    _e2eeKeySyncInProgress = true;
    notifyListeners();
    try {
      final ok =
          await _e2eeService.reclaimActiveKeyOnServer(authProvider);
      _hasMissingServerE2eeKey = !ok;
      if (ok) {
        await retryPendingDecrypt();
      }
      return ok;
    } on E2eeKeyStorageException catch (e) {
      setE2eeKeyStorageError(e);
      return false;
    } finally {
      _e2eeKeySyncInProgress = false;
      notifyListeners();
    }
  }

  void reset() {
    _sessionEpoch++;
    _lastIncomingKeySyncPromptAt = null;
    _pendingKeySyncRequest = null;
    _ownKeySyncFingerprint = null;
    _retryingPendingDecrypt = false;
    _decryptingMessageIds.clear();
    _failedDecryptMessageIds.clear();
    _hasMissingServerE2eeKey = false;
    _e2eeKeySyncInProgress = false;
    _e2eeKeyStorageError = false;
    onKeySyncApprovalRequested = null;
    debugKeySyncSignalObserver = null;
    notifyListeners();
  }
}
