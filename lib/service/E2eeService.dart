import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'IE2eeService.dart';

class PeerE2eeKey {
  final String userId;
  final String identityPublicKey;
  final int keyVersion;
  final String algorithm;
  final DateTime? fetchedAt;

  const PeerE2eeKey({
    required this.userId,
    required this.identityPublicKey,
    required this.keyVersion,
    required this.algorithm,
    this.fetchedAt,
  });

  factory PeerE2eeKey.fromJson(
    Map<String, dynamic> json, {
    String? fallbackUserId,
    DateTime? fetchedAt,
  }) {
    final cachedAtRaw = json['cachedAt']?.toString();
    final parsedCachedAt =
        fetchedAt ?? (cachedAtRaw != null ? DateTime.tryParse(cachedAtRaw) : null);
    return PeerE2eeKey(
      userId: (json['userId'] ?? fallbackUserId ?? '').toString(),
      identityPublicKey: (json['identityPublicKey'] ?? '').toString(),
      keyVersion: json['keyVersion'] is num
          ? (json['keyVersion'] as num).toInt()
          : int.tryParse(json['keyVersion']?.toString() ?? '') ?? 1,
      algorithm:
          (json['algorithm'] ?? E2eeService.algorithmName).toString(),
      fetchedAt: parsedCachedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'identityPublicKey': identityPublicKey,
        'keyVersion': keyVersion,
        'algorithm': algorithm,
        if (fetchedAt != null)
          'cachedAt': fetchedAt!.toUtc().toIso8601String(),
      };
}

class EncryptedMessagePayload {
  final String content;
  final String encryptionAlgorithm;
  final int senderKeyVersion;
  final String encryptionIv;

  const EncryptedMessagePayload({
    required this.content,
    required this.encryptionAlgorithm,
    required this.senderKeyVersion,
    required this.encryptionIv,
  });
}

class KeySyncApprovalRequest {
  final String requesterUserId;
  final String deviceId;
  final String? deviceName;
  final String publicKey;
  final int keyVersion;
  final String fingerprint;
  final DateTime receivedAt;
  final DateTime expiresAt;

  const KeySyncApprovalRequest({
    required this.requesterUserId,
    required this.deviceId,
    this.deviceName,
    required this.publicKey,
    required this.keyVersion,
    required this.fingerprint,
    required this.receivedAt,
    required this.expiresAt,
  });

  bool isExpiredAt([DateTime? now]) =>
      (now ?? DateTime.now()).isAfter(expiresAt);

  bool get isExpired => isExpiredAt();
}

class E2eeKeyStorageException implements Exception {
  final String message;
  final bool isReadError;
  final Object? cause;

  const E2eeKeyStorageException(
    this.message, {
    required this.isReadError,
    this.cause,
  });

  @override
  String toString() => 'E2eeKeyStorageException($message)';
}

class _DeviceKeyRecord {
  final SimpleKeyPair keyPair;
  final String publicKeyBase64;
  final int keyVersion;

  const _DeviceKeyRecord({
    required this.keyPair,
    required this.publicKeyBase64,
    required this.keyVersion,
  });
}

/// Manages device E2EE identity keys (X25519 + AES-GCM), public key uploads,
/// peer key caching, 1-on-1 encryption, and group batch-key encryption.
class E2eeService implements IE2eeService {
  E2eeService._();

  static final E2eeService instance = E2eeService._();

  static const String algorithmName = 'X25519-AES-GCM';
  static const int _gcmTagLength = 16;
  static const Duration _timeout = Duration(seconds: 12);
  static const Duration _missingKeyRetryCooldown = Duration(seconds: 60);
  static const Duration _peerKeyCacheTtl = Duration(minutes: 2);

  FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  @visibleForTesting
  void debugSetSecureStorage(FlutterSecureStorage? storage) {
    _secureStorage = storage ?? const FlutterSecureStorage();
    clearMemoryCaches();
  }

  final X25519 _x25519 = X25519();
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final Sha256 _sha256 = Sha256();

  /// Computes a short verification fingerprint (first 8 bytes of SHA-256,
  /// formatted like `AB12-CD34-EF56-7890`) from a base64 public key.
  static Future<String> computePublicKeyFingerprint(
    String publicKeyBase64,
  ) async {
    final normalized = publicKeyBase64.trim();
    List<int> inputBytes;
    try {
      inputBytes = base64Decode(normalized);
    } catch (_) {
      inputBytes = utf8.encode(normalized);
    }
    final digest = await _sha256.hash(inputBytes);
    final hex = digest.bytes
        .take(8)
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-'
        '${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  Future<String?> getOwnPublicKeyFingerprint(AuthProvider authProvider) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty) return null;
    final keyring = await _loadOrCreateKeyring(userId);
    if (keyring.isEmpty) return null;
    return computePublicKeyFingerprint(keyring.first.publicKeyBase64);
  }

  final Map<String, _DeviceKeyRecord> _identityCache = {};
  final Map<String, List<_DeviceKeyRecord>> _keyringCache = {};
  final Map<String, Set<String>> _siblingPublicKeysCache = {};
  final Map<String, Future<void>> _inFlightUploads = {};
  final Map<String, PeerE2eeKey> _peerKeyCache = {};
  final Map<String, DateTime> _missingPeerKeysAt = {};
  final Map<String, Future<PeerE2eeKey?>> _inFlightPeerFetch = {};
  final Map<String, SecretKey> _derivedKeyCache = {};
  final Map<String, String> _decryptedTextCache = {};
  final Map<String, DateTime> _outgoingSyncRequests = {};
  final Map<String, DateTime> _approvedSyncTargets = {};

  static const Duration _syncApprovalWindow = Duration(minutes: 5);

  static String _privStorageKey(String userId) => 'e2ee_x25519_priv_$userId';
  static String _pubStorageKey(String userId) => 'e2ee_x25519_pub_$userId';
  static String _keyringStorageKey(String userId) =>
      'e2ee_x25519_keyring_$userId';
  static String _verPrefsKey(String userId) => 'e2ee_key_version_$userId';
  static String _uploadedPubPrefsKey(String userId) =>
      'e2ee_uploaded_pub_$userId';
  static String _siblingPubsPrefsKey(String userId) =>
      'e2ee_sibling_pubs_$userId';
  static String _peerCachePrefsKey(String userId) => 'e2ee_peer_key_$userId';

  void clearMemoryCaches() {
    _identityCache.clear();
    _keyringCache.clear();
    _siblingPublicKeysCache.clear();
    _peerKeyCache.clear();
    _missingPeerKeysAt.clear();
    _derivedKeyCache.clear();
    _decryptedTextCache.clear();
  }

  void clearKeySyncSessions() {
    _outgoingSyncRequests.clear();
    _approvedSyncTargets.clear();
  }

  bool _isPeerKeyFresh(PeerE2eeKey key) {
    final ts = key.fetchedAt;
    if (ts == null) return false;
    return DateTime.now().difference(ts) < _peerKeyCacheTtl;
  }

  String? getCachedPlaintext(String userId, MessageResponse message) {
    if (!message.isEncrypted) return message.content;
    return _decryptedTextCache['$userId:${message.id}:${message.content.hashCode}'];
  }

  void rememberPlaintext(
    String userId,
    MessageResponse message,
    String plaintext,
  ) {
    if (message.id.isEmpty) return;
    _decryptedTextCache['$userId:${message.id}:${message.content.hashCode}'] =
        plaintext;
  }

  // ---------------------------------------------------------------------------
  // 1. Device Identity Key Pair & Public Key Upload
  // ---------------------------------------------------------------------------

  _DeviceKeyRecord _recordFromBase64({
    required String privB64,
    required String pubB64,
    required int keyVersion,
  }) {
    final privBytes = base64Decode(privB64);
    final pubBytes = base64Decode(pubB64);
    final keyPair = SimpleKeyPairData(
      privBytes,
      publicKey: SimplePublicKey(pubBytes, type: KeyPairType.x25519),
      type: KeyPairType.x25519,
    );
    return _DeviceKeyRecord(
      keyPair: keyPair,
      publicKeyBase64: pubB64,
      keyVersion: keyVersion,
    );
  }

  Future<List<_DeviceKeyRecord>> _loadOrCreateKeyring(String userId) async {
    if (userId.isEmpty) return const [];
    final cachedRing = _keyringCache[userId];
    if (cachedRing != null && cachedRing.isNotEmpty) {
      _identityCache[userId] = cachedRing.first;
      return cachedRing;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedVer = prefs.getInt(_verPrefsKey(userId)) ?? 1;

      String? privB64;
      String? pubB64;
      String? keyringRaw;
      try {
        privB64 = await _secureStorage.read(key: _privStorageKey(userId));
        pubB64 = await _secureStorage.read(key: _pubStorageKey(userId));
        keyringRaw = await _secureStorage.read(key: _keyringStorageKey(userId));
      } catch (e) {
        debugPrint('[E2EE] SecureStorage read error: $e');
        throw E2eeKeyStorageException(
          'Unable to read encrypted identity keys from secure storage.',
          isReadError: true,
          cause: e,
        );
      }

      final records = <_DeviceKeyRecord>[];
      final seenPubs = <String>{};

      void addIfValid(String? priv, String? pub, int kv) {
        if (priv == null || priv.isEmpty || pub == null || pub.isEmpty) return;
        if (!seenPubs.add(pub)) return;
        try {
          records.add(
            _recordFromBase64(privB64: priv, pubB64: pub, keyVersion: kv),
          );
        } catch (_) {}
      }

      addIfValid(privB64, pubB64, savedVer);

      if (keyringRaw != null && keyringRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(keyringRaw);
          if (decoded is List) {
            for (final item in decoded.whereType<Map>()) {
              final map = Map<String, dynamic>.from(item);
              final kv = map['kv'] is num ? (map['kv'] as num).toInt() : 1;
              addIfValid(
                map['priv']?.toString(),
                map['pub']?.toString(),
                kv,
              );
            }
          }
        } catch (_) {}
      }

      final hasStoredData =
          (privB64 != null && privB64.isNotEmpty) ||
          (pubB64 != null && pubB64.isNotEmpty) ||
          (keyringRaw != null && keyringRaw.isNotEmpty);

      if (records.isEmpty) {
        if (hasStoredData) {
          throw const E2eeKeyStorageException(
            'Stored identity keys could not be decoded.',
            isReadError: true,
          );
        }
        final keyPair = await _x25519.newKeyPair();
        final pubKey = await keyPair.extractPublicKey();
        final newPubB64 = base64Encode(pubKey.bytes);
        final created = _DeviceKeyRecord(
          keyPair: keyPair,
          publicKeyBase64: newPubB64,
          keyVersion: savedVer,
        );
        records.add(created);
        await _persistKeyring(userId, records, active: created);
      } else if (keyringRaw == null || keyringRaw.isEmpty) {
        await _persistKeyring(userId, records, active: records.first);
      }

      _keyringCache[userId] = records;
      _identityCache[userId] = records.first;
      return records;
    } on E2eeKeyStorageException {
      rethrow;
    } catch (e) {
      debugPrint('[E2EE] Failed to load or create identity keyring: $e');
      return const [];
    }
  }

  Future<void> _persistKeyring(
    String userId,
    List<_DeviceKeyRecord> records, {
    required _DeviceKeyRecord active,
  }) async {
    final ordered = <_DeviceKeyRecord>[
      active,
      ...records.where((r) => r.publicKeyBase64 != active.publicKeyBase64),
    ];
    final serialized = <Map<String, dynamic>>[];
    String? activePrivB64;

    for (final rec in ordered) {
      final privBytes = await rec.keyPair.extractPrivateKeyBytes();
      final privB64 = base64Encode(privBytes);
      activePrivB64 ??= privB64;
      serialized.add({
        'priv': privB64,
        'pub': rec.publicKeyBase64,
        'kv': rec.keyVersion,
      });
    }

    try {
      if (activePrivB64 != null) {
        await _secureStorage.write(
          key: _privStorageKey(userId),
          value: activePrivB64,
        );
      }
      await _secureStorage.write(
        key: _pubStorageKey(userId),
        value: active.publicKeyBase64,
      );
      await _secureStorage.write(
        key: _keyringStorageKey(userId),
        value: jsonEncode(serialized),
      );
    } catch (e) {
      debugPrint('[E2EE] SecureStorage write error: $e');
      throw E2eeKeyStorageException(
        'Unable to save encrypted identity keys to secure storage.',
        isReadError: false,
        cause: e,
      );
    }

    _keyringCache[userId] = ordered;
    _identityCache[userId] = active;
  }

  Future<Set<String>> _loadSiblingPublicKeys(String userId) async {
    final cached = _siblingPublicKeysCache[userId];
    if (cached != null) return cached;
    final set = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_siblingPubsPrefsKey(userId));
      if (raw != null) {
        set.addAll(raw.map((e) => e.trim()).where((e) => e.isNotEmpty));
      }
    } catch (_) {}
    _siblingPublicKeysCache[userId] = set;
    return set;
  }

  Future<void> _rememberSiblingPublicKey(
    String userId,
    String publicKeyBase64,
  ) async {
    final pub = publicKeyBase64.trim();
    if (userId.isEmpty || pub.isEmpty) return;
    final set = await _loadSiblingPublicKeys(userId);
    if (!set.add(pub)) return;
    while (set.length > 8) {
      set.remove(set.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_siblingPubsPrefsKey(userId), set.toList());
    } catch (_) {}
  }

  /// Ensures this device has an X25519 key pair in secure storage and its
  /// public key is registered with `PUT /api/e2ee/keys/me` when needed.
  ///
  /// When [forceReclaim] is true, explicitly re-registers this device's active
  /// public key on the server (used when another session's key is missing/lost
  /// and the user wants new incoming messages encrypted for this device).
  Future<void> ensureIdentityKeyUploaded(
    AuthProvider authProvider, {
    bool forceReclaim = false,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty || authProvider.accessToken == null) return;

    final inFlight = _inFlightUploads[userId];
    if (inFlight != null) {
      await inFlight;
      if (!forceReclaim) return;
    }

    final future = () async {
      final keyring = await _loadOrCreateKeyring(userId);
      if (keyring.isEmpty) return;
      var identity = keyring.first;

      final prefs = await SharedPreferences.getInstance();
      final uploadedPub = prefs.getString(_uploadedPubPrefsKey(userId));

      final serverKey = await getPeerKey(
        authProvider,
        userId,
        forceRefresh: true,
      );
      if (serverKey != null && serverKey.identityPublicKey.isNotEmpty) {
        final existingIdx = keyring.indexWhere(
          (r) => r.publicKeyBase64 == serverKey.identityPublicKey,
        );
        if (existingIdx != -1) {
          final matching = keyring[existingIdx];
          if (existingIdx != 0 || matching.keyVersion != serverKey.keyVersion) {
            final updated = _DeviceKeyRecord(
              keyPair: matching.keyPair,
              publicKeyBase64: matching.publicKeyBase64,
              keyVersion: serverKey.keyVersion,
            );
            await _persistKeyring(userId, keyring, active: updated);
          }
          await prefs.setString(
            _uploadedPubPrefsKey(userId),
            serverKey.identityPublicKey,
          );
          await prefs.setInt(_verPrefsKey(userId), serverKey.keyVersion);
          return;
        }

        // Another device already owns this server key; remember it as a sibling
        // device key so messages from us wrap for that device as well.
        await _rememberSiblingPublicKey(userId, serverKey.identityPublicKey);
        if (!forceReclaim && uploadedPub == identity.publicKeyBase64) {
          // Wait for device-to-device sync rather than overwriting the newer
          // device's key on the server.
          return;
        }
      } else if (!forceReclaim && uploadedPub == identity.publicKeyBase64) {
        return;
      }

      try {
        final response = await authProvider
            .authorizedRequest((token) async {
              return await http.put(
                Uri.parse('$REST_URL/api/e2ee/keys/me'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({
                  'identityPublicKey': identity.publicKeyBase64,
                  'algorithm': algorithmName,
                }),
              );
            })
            .timeout(_timeout);

        if (response.statusCode == 200 ||
            response.statusCode == 201 ||
            response.statusCode == 204) {
          var version = identity.keyVersion;
          if (response.body.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(response.body);
              if (decoded is Map<String, dynamic> &&
                  decoded['keyVersion'] is num) {
                version = (decoded['keyVersion'] as num).toInt();
              }
            } catch (_) {}
          }
          final updated = _DeviceKeyRecord(
            keyPair: identity.keyPair,
            publicKeyBase64: identity.publicKeyBase64,
            keyVersion: version,
          );
          await _persistKeyring(userId, keyring, active: updated);
          await prefs.setString(
            _uploadedPubPrefsKey(userId),
            identity.publicKeyBase64,
          );
          await prefs.setInt(_verPrefsKey(userId), version);
          final selfKey = PeerE2eeKey(
            userId: userId,
            identityPublicKey: updated.publicKeyBase64,
            keyVersion: version,
            algorithm: algorithmName,
            fetchedAt: DateTime.now(),
          );
          _peerKeyCache[userId] = selfKey;
          _missingPeerKeysAt.remove(userId);
          await prefs.setString(
            _peerCachePrefsKey(userId),
            jsonEncode(selfKey.toJson()),
          );
          debugPrint('[E2EE] Uploaded identity public key (v$version).');
        } else {
          debugPrint(
            '[E2EE] Key upload returned ${response.statusCode}: ${response.body}',
          );
        }
      } on E2eeKeyStorageException {
        rethrow;
      } catch (e) {
        debugPrint('[E2EE] Error uploading identity public key: $e');
      }
    }();

    _inFlightUploads[userId] = future;
    try {
      await future;
    } finally {
      _inFlightUploads.remove(userId);
    }
  }

  /// Reports whether the server's active public key for the signed-in account
  /// matches any private key currently stored in this device's keyring.
  Future<({bool hasMissingServerKey, int serverVersion, int localVersion})>
      getServerKeySyncStatus(
    AuthProvider authProvider, {
    bool forceRefresh = false,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty) {
      return (hasMissingServerKey: false, serverVersion: 0, localVersion: 0);
    }
    final keyring = await _loadOrCreateKeyring(userId);
    final localVer = keyring.isEmpty ? 0 : keyring.first.keyVersion;
    final serverKey = await getPeerKey(
      authProvider,
      userId,
      forceRefresh: forceRefresh,
    );
    if (serverKey == null || serverKey.identityPublicKey.isEmpty) {
      return (
        hasMissingServerKey: false,
        serverVersion: localVer,
        localVersion: localVer,
      );
    }
    final hasKeyLocally =
        keyring.any((r) => r.publicKeyBase64 == serverKey.identityPublicKey);
    return (
      hasMissingServerKey: !hasKeyLocally,
      serverVersion: serverKey.keyVersion,
      localVersion: localVer,
    );
  }

  /// Re-registers this device's active public key on the server so all new
  /// incoming messages from contacts are encrypted for this device.
  Future<bool> reclaimActiveKeyOnServer(AuthProvider authProvider) async {
    await ensureIdentityKeyUploaded(authProvider, forceReclaim: true);
    final status = await getServerKeySyncStatus(
      authProvider,
      forceRefresh: true,
    );
    return !status.hasMissingServerKey;
  }

  // ---------------------------------------------------------------------------
  // 2. Peer Key Fetch & Batch Cache
  // ---------------------------------------------------------------------------

  Future<PeerE2eeKey?> getPeerKey(
    AuthProvider authProvider,
    String userId, {
    int? expectedVersion,
    bool forceRefresh = false,
  }) async {
    final uid = userId.trim();
    if (uid.isEmpty) return null;

    PeerE2eeKey? staleFallback;
    final mem = _peerKeyCache[uid];
    if (mem != null && mem.identityPublicKey.isNotEmpty) {
      staleFallback = mem;
      if (!forceRefresh) {
        if (_isPeerKeyFresh(mem) &&
            (expectedVersion == null || mem.keyVersion == expectedVersion)) {
          return mem;
        }
        // Suppress repeated network requests if key was fetched recently (within 30s)
        if (mem.fetchedAt != null &&
            DateTime.now().difference(mem.fetchedAt!) < const Duration(seconds: 30)) {
          return mem;
        }
      }
    }

    if (staleFallback == null || (!forceRefresh && expectedVersion == null)) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_peerCachePrefsKey(uid));
      if (raw != null && raw.isNotEmpty) {
        try {
          final parsed = PeerE2eeKey.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
            fallbackUserId: uid,
          );
          if (parsed.identityPublicKey.isNotEmpty) {
            staleFallback ??= parsed;
            if (!forceRefresh &&
                expectedVersion == null &&
                _isPeerKeyFresh(parsed)) {
              _peerKeyCache[uid] = parsed;
              return parsed;
            }
          }
        } catch (_) {}
      }
    }

    final missedAt = _missingPeerKeysAt[uid];
    if (!forceRefresh &&
        expectedVersion == null &&
        missedAt != null &&
        DateTime.now().difference(missedAt) < _missingKeyRetryCooldown) {
      return staleFallback;
    }

    final cacheKey = '$uid:${expectedVersion ?? 'latest'}:$forceRefresh';
    final existing = _inFlightPeerFetch[cacheKey];
    if (existing != null) return existing;

    final future = () async {
      try {
        final response = await authProvider
            .authorizedRequest((token) async {
              return await http.get(
                Uri.parse('$REST_URL/api/e2ee/keys/$uid'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
              );
            })
            .timeout(_timeout);

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body) as Map<String, dynamic>;
          final key = PeerE2eeKey.fromJson(
            decoded,
            fallbackUserId: uid,
            fetchedAt: DateTime.now(),
          );
          if (key.identityPublicKey.isNotEmpty) {
            _peerKeyCache[uid] = key;
            _missingPeerKeysAt.remove(uid);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              _peerCachePrefsKey(uid),
              jsonEncode(key.toJson()),
            );
            return key;
          }
        } else if (response.statusCode == 404) {
          _missingPeerKeysAt[uid] = DateTime.now();
        }
      } catch (e) {
        debugPrint('[E2EE] Error fetching key for $uid: $e');
      }
      return staleFallback;
    }();

    _inFlightPeerFetch[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlightPeerFetch.remove(cacheKey);
    }
  }

  Future<Map<String, PeerE2eeKey>> getBatchKeys(
    AuthProvider authProvider,
    List<String> userIds, {
    bool forceRefresh = false,
  }) async {
    final result = <String, PeerE2eeKey>{};
    final toFetch = <String>[];

    for (final id in userIds.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      final cached = _peerKeyCache[id];
      if (!forceRefresh &&
          cached != null &&
          cached.identityPublicKey.isNotEmpty &&
          _isPeerKeyFresh(cached)) {
        result[id] = cached;
      } else {
        toFetch.add(id);
      }
    }

    if (toFetch.isEmpty) return result;

    try {
      final response = await authProvider
          .authorizedRequest((token) async {
            return await http.post(
              Uri.parse('$REST_URL/api/e2ee/keys/batch'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({'userIds': toFetch.toSet().toList()}),
            );
          })
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now();

        void storeEntry(PeerE2eeKey key) {
          if (key.userId.isEmpty || key.identityPublicKey.isEmpty) return;
          final stamped = PeerE2eeKey(
            userId: key.userId,
            identityPublicKey: key.identityPublicKey,
            keyVersion: key.keyVersion,
            algorithm: key.algorithm,
            fetchedAt: now,
          );
          _peerKeyCache[key.userId] = stamped;
          _missingPeerKeysAt.remove(key.userId);
          result[key.userId] = stamped;
          prefs.setString(
            _peerCachePrefsKey(key.userId),
            jsonEncode(stamped.toJson()),
          );
        }

        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            storeEntry(PeerE2eeKey.fromJson(Map<String, dynamic>.from(item)));
          }
        } else if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          if (map['keys'] is List) {
            for (final item in (map['keys'] as List).whereType<Map>()) {
              storeEntry(PeerE2eeKey.fromJson(Map<String, dynamic>.from(item)));
            }
          } else {
            map.forEach((uid, value) {
              if (value is Map) {
                storeEntry(
                  PeerE2eeKey.fromJson(
                    Map<String, dynamic>.from(value),
                    fallbackUserId: uid.toString(),
                  ),
                );
              }
            });
          }
        }
      }
    } catch (e) {
      debugPrint('[E2EE] Error fetching batch keys: $e');
    }

    // Fallback to stale cached keys if offline.
    for (final id in toFetch) {
      if (result.containsKey(id)) continue;
      final mem = _peerKeyCache[id];
      if (mem != null && mem.identityPublicKey.isNotEmpty) {
        result[id] = mem;
      }
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // 3. Key Derivation & AES-GCM Primitives
  // ---------------------------------------------------------------------------

  Future<SecretKey> _derivePairwiseAesKey({
    required _DeviceKeyRecord myIdentity,
    required String peerPublicKeyBase64,
  }) async {
    final cacheId = '${myIdentity.publicKeyBase64}:$peerPublicKeyBase64';
    final cached = _derivedKeyCache[cacheId];
    if (cached != null) return cached;

    final peerPubBytes = base64Decode(peerPublicKeyBase64);
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myIdentity.keyPair,
      remotePublicKey: SimplePublicKey(peerPubBytes, type: KeyPairType.x25519),
    );
    final derived = await _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: const <int>[],
      info: utf8.encode('love-in-chat-e2ee-v1'),
    );
    _derivedKeyCache[cacheId] = derived;
    return derived;
  }

  Future<({String ciphertextBase64, String ivBase64})> _aesGcmEncryptBytes(
    List<int> plainBytes,
    SecretKey key,
  ) async {
    final nonce = _aesGcm.newNonce();
    final box = await _aesGcm.encrypt(
      plainBytes,
      secretKey: key,
      nonce: nonce,
    );
    final combined = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
    return (
      ciphertextBase64: base64Encode(combined),
      ivBase64: base64Encode(nonce),
    );
  }

  Future<List<int>> _aesGcmDecryptBytes({
    required String ciphertextBase64,
    required String ivBase64,
    required SecretKey key,
  }) async {
    final combined = base64Decode(ciphertextBase64);
    if (combined.length <= _gcmTagLength) {
      throw StateError('Invalid AES-GCM ciphertext length');
    }
    final cipherText = combined.sublist(0, combined.length - _gcmTagLength);
    final macBytes = combined.sublist(combined.length - _gcmTagLength);
    final nonce = base64Decode(ivBase64);

    return await _aesGcm.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
      secretKey: key,
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Encrypt (1-on-1 & Group)
  // ---------------------------------------------------------------------------

  Future<EncryptedMessagePayload?> encryptMessageForConversation(
    AuthProvider authProvider, {
    required ConversationResponse? conversation,
    required String plaintext,
  }) async {
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty || conversation == null) return null;

    await ensureIdentityKeyUploaded(authProvider);

    if (conversation.type == ConversationType.GROUP) {
      final memberIds = conversation.members
          .where((m) => m.leftAt == null)
          .map((m) => m.userId)
          .toList();
      return encryptGroupMessage(
        authProvider,
        memberUserIds: memberIds,
        plaintext: plaintext,
      );
    }

    final other = conversation.members
        .where((m) => m.userId != myUserId && m.leftAt == null)
        .firstOrNull;
    if (other == null) return null;

    return encryptDirectMessage(
      authProvider,
      recipientUserId: other.userId,
      plaintext: plaintext,
    );
  }

  Future<EncryptedMessagePayload?> encryptDirectMessage(
    AuthProvider authProvider, {
    required String recipientUserId,
    required String plaintext,
  }) async {
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty) return null;

    final keyring = await _loadOrCreateKeyring(myUserId);
    if (keyring.isEmpty) return null;
    var myIdentity = keyring.first;

    final recipientKey = await getPeerKey(authProvider, recipientUserId);
    if (recipientKey == null || recipientKey.identityPublicKey.isEmpty) {
      return null;
    }

    // Check whether another device of the same account updated the server key.
    final serverSelfKey = await getPeerKey(authProvider, myUserId);
    if (serverSelfKey != null && serverSelfKey.identityPublicKey.isNotEmpty) {
      final match = keyring
          .where((r) => r.publicKeyBase64 == serverSelfKey.identityPublicKey)
          .firstOrNull;
      if (match != null) {
        myIdentity = match;
      } else {
        await _rememberSiblingPublicKey(
          myUserId,
          serverSelfKey.identityPublicKey,
        );
      }
    }

    final siblingPubs = (await _loadSiblingPublicKeys(myUserId))
        .where((p) => p != myIdentity.publicKeyBase64)
        .toSet();
    if (serverSelfKey != null &&
        serverSelfKey.identityPublicKey.isNotEmpty &&
        serverSelfKey.identityPublicKey != myIdentity.publicKeyBase64) {
      siblingPubs.add(serverSelfKey.identityPublicKey);
    }

    // If sibling devices exist for the same user, wrap the message key for
    // both the peer and every known own-device key so all devices decrypt.
    if (siblingPubs.isNotEmpty) {
      return encryptGroupMessage(
        authProvider,
        memberUserIds: [recipientUserId, myUserId],
        plaintext: plaintext,
        forcedKeys: {
          recipientUserId: recipientKey,
          myUserId: ?serverSelfKey,
        },
        extraSelfPublicKeys: siblingPubs,
      );
    }

    try {
      final aesKey = await _derivePairwiseAesKey(
        myIdentity: myIdentity,
        peerPublicKeyBase64: recipientKey.identityPublicKey,
      );
      final encrypted = await _aesGcmEncryptBytes(
        utf8.encode(plaintext),
        aesKey,
      );
      return EncryptedMessagePayload(
        content: encrypted.ciphertextBase64,
        encryptionAlgorithm: algorithmName,
        senderKeyVersion: myIdentity.keyVersion,
        encryptionIv: encrypted.ivBase64,
      );
    } catch (e) {
      debugPrint('[E2EE] Direct encrypt failed: $e');
      return null;
    }
  }

  Future<EncryptedMessagePayload?> encryptGroupMessage(
    AuthProvider authProvider, {
    required List<String> memberUserIds,
    required String plaintext,
    Map<String, PeerE2eeKey>? forcedKeys,
    Set<String>? extraSelfPublicKeys,
  }) async {
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty) return null;

    final keyring = await _loadOrCreateKeyring(myUserId);
    if (keyring.isEmpty) return null;
    var myIdentity = keyring.first;

    final targets = {...memberUserIds, myUserId}.toList();
    final batchKeys = await getBatchKeys(authProvider, targets);
    if (forcedKeys != null) {
      batchKeys.addAll(forcedKeys);
    }
    if (batchKeys.isEmpty) return null;

    final serverSelfKey = batchKeys[myUserId];
    if (serverSelfKey != null && serverSelfKey.identityPublicKey.isNotEmpty) {
      final match = keyring
          .where((r) => r.publicKeyBase64 == serverSelfKey.identityPublicKey)
          .firstOrNull;
      if (match != null) {
        myIdentity = match;
      } else {
        await _rememberSiblingPublicKey(
          myUserId,
          serverSelfKey.identityPublicKey,
        );
      }
    }

    try {
      // 1. Generate one random AES-256 message key and encrypt the message once.
      final msgKey = await _aesGcm.newSecretKey();
      final msgKeyBytes = await msgKey.extractBytes();
      final msgEncrypted = await _aesGcmEncryptBytes(
        utf8.encode(plaintext),
        msgKey,
      );

      // 2. Wrap the message AES key individually for each member's public key.
      final wrappedKeys = <String, Map<String, dynamic>>{};
      for (final entry in batchKeys.entries) {
        final pairKey = await _derivePairwiseAesKey(
          myIdentity: myIdentity,
          peerPublicKeyBase64: entry.value.identityPublicKey,
        );
        final wrapped = await _aesGcmEncryptBytes(msgKeyBytes, pairKey);
        wrappedKeys[entry.key] = {
          'iv': wrapped.ivBase64,
          'k': wrapped.ciphertextBase64,
          'kv': entry.value.keyVersion,
        };
      }

      // Ensure sender can always decrypt their own message even if
      // backend batch lookup didn't echo myUserId or rotated to another device.
      if (!wrappedKeys.containsKey(myUserId)) {
        final selfPairKey = await _derivePairwiseAesKey(
          myIdentity: myIdentity,
          peerPublicKeyBase64: myIdentity.publicKeyBase64,
        );
        final selfWrapped = await _aesGcmEncryptBytes(msgKeyBytes, selfPairKey);
        wrappedKeys[myUserId] = {
          'iv': selfWrapped.ivBase64,
          'k': selfWrapped.ciphertextBase64,
          'kv': myIdentity.keyVersion,
        };
      }

      // Also wrap for every known own-device key (active, keyring, sibling pubs)
      // keyed by that device's public key under `selfKeys`.
      // Interim design note: keep `selfKeys` multi-device wrapping here for
      // now; future work will migrate to per-device keys without sharing
      // private keys across devices.
      final ownPubKeys = <String>{
        myIdentity.publicKeyBase64,
        for (final rec in keyring) rec.publicKeyBase64,
        ...await _loadSiblingPublicKeys(myUserId),
        ...?extraSelfPublicKeys,
        if (serverSelfKey != null && serverSelfKey.identityPublicKey.isNotEmpty)
          serverSelfKey.identityPublicKey,
      };
      final selfKeys = <String, Map<String, dynamic>>{};
      for (final pub in ownPubKeys) {
        final pairKey = await _derivePairwiseAesKey(
          myIdentity: myIdentity,
          peerPublicKeyBase64: pub,
        );
        final wrapped = await _aesGcmEncryptBytes(msgKeyBytes, pairKey);
        selfKeys[pub] = {
          'iv': wrapped.ivBase64,
          'k': wrapped.ciphertextBase64,
        };
      }

      final envelope = jsonEncode({
        'v': 1,
        'alg': 'X25519-AES-GCM-GROUP',
        'senderKeyVersion': myIdentity.keyVersion,
        'spub': myIdentity.publicKeyBase64,
        'iv': msgEncrypted.ivBase64,
        'ciphertext': msgEncrypted.ciphertextBase64,
        'keys': wrappedKeys,
        if (selfKeys.isNotEmpty) 'selfKeys': selfKeys,
      });

      return EncryptedMessagePayload(
        content: envelope,
        encryptionAlgorithm: algorithmName,
        senderKeyVersion: myIdentity.keyVersion,
        encryptionIv: msgEncrypted.ivBase64,
      );
    } catch (e) {
      debugPrint('[E2EE] Group encrypt failed: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 5. Decrypt (Chat Room & Chat List)
  // ---------------------------------------------------------------------------

  Future<MessageResponse> decryptMessage(
    AuthProvider authProvider,
    MessageResponse message, {
    ConversationResponse? conversation,
  }) async {
    final supportsE2ee = message.type == MessageType.TEXT ||
        message.type == MessageType.IMAGE ||
        message.type == MessageType.VIDEO;
    if (!message.isEncrypted || !supportsE2ee) {
      return message;
    }
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty) return message;

    final cachedPlain = getCachedPlaintext(myUserId, message);
    if (cachedPlain != null) {
      return message.copyWith(decryptedContent: cachedPlain);
    }

    final keyring = await _loadOrCreateKeyring(myUserId);
    if (keyring.isEmpty) return message;

    for (final forceRefresh in const [false, true]) {
      try {
        final rawContent = message.content.trim();
        String? plaintext;

        if (rawContent.startsWith('{')) {
          Map<String, dynamic>? envelope;
          try {
            final decoded = jsonDecode(rawContent);
            if (decoded is Map<String, dynamic> &&
                decoded.containsKey('keys') &&
                decoded.containsKey('ciphertext')) {
              envelope = decoded;
            }
          } catch (_) {}

          if (envelope != null) {
            plaintext = await _decryptGroupEnvelope(
              authProvider,
              myUserId: myUserId,
              keyring: keyring,
              message: message,
              envelope: envelope,
              forceRefreshKeys: forceRefresh,
            );
          }
        }

        plaintext ??= await _decryptDirectCiphertext(
          authProvider,
          myUserId: myUserId,
          keyring: keyring,
          message: message,
          conversation: conversation,
          forceRefreshKeys: forceRefresh,
        );

        if (plaintext != null) {
          rememberPlaintext(myUserId, message, plaintext);
          return message.copyWith(decryptedContent: plaintext);
        }
      } catch (e) {
        debugPrint(
          '[E2EE] Decrypt error (refresh=$forceRefresh) on message ${message.id}: $e',
        );
      }
    }
    return message;
  }

  Future<String?> _decryptGroupEnvelope(
    AuthProvider authProvider, {
    required String myUserId,
    required List<_DeviceKeyRecord> keyring,
    required MessageResponse message,
    required Map<String, dynamic> envelope,
    required bool forceRefreshKeys,
  }) async {
    final msgIv = (envelope['iv'] ?? message.encryptionIv)?.toString();
    final ciphertext = envelope['ciphertext']?.toString();
    if (msgIv == null || ciphertext == null) return null;

    final spub = envelope['spub']?.toString().trim();
    final senderPubCandidates = <String>[];
    void addSenderPub(String? p) {
      final trimmed = p?.trim();
      if (trimmed != null &&
          trimmed.isNotEmpty &&
          !senderPubCandidates.contains(trimmed)) {
        senderPubCandidates.add(trimmed);
      }
    }

    if (message.senderId == myUserId) {
      addSenderPub(spub);
      for (final rec in keyring) {
        addSenderPub(rec.publicKeyBase64);
      }
    } else {
      final senderKey = await getPeerKey(
        authProvider,
        message.senderId,
        expectedVersion: forceRefreshKeys ? null : message.senderKeyVersion,
        forceRefresh: forceRefreshKeys,
      );
      addSenderPub(senderKey?.identityPublicKey);
      addSenderPub(spub);
    }

    if (senderPubCandidates.isEmpty) return null;

    final selfKeysRaw = envelope['selfKeys'];
    final keysMap = envelope['keys'];
    final myEntryRaw = keysMap is Map ? keysMap[myUserId] : null;

    final attempts = <({
      _DeviceKeyRecord identity,
      String wrapIv,
      String wrappedKey,
    })>[];

    if (selfKeysRaw is Map) {
      for (final rec in keyring) {
        final entry = selfKeysRaw[rec.publicKeyBase64];
        if (entry is Map) {
          final wIv = entry['iv']?.toString();
          final wKey = entry['k']?.toString();
          if (wIv != null && wKey != null) {
            attempts.add((identity: rec, wrapIv: wIv, wrappedKey: wKey));
          }
        }
      }
    }

    if (myEntryRaw is Map) {
      final wIv = myEntryRaw['iv']?.toString();
      final wKey = myEntryRaw['k']?.toString();
      if (wIv != null && wKey != null) {
        for (final rec in keyring) {
          attempts.add((identity: rec, wrapIv: wIv, wrappedKey: wKey));
        }
      }
    }

    for (final attempt in attempts) {
      for (final senderPub in senderPubCandidates) {
        try {
          final pairKey = await _derivePairwiseAesKey(
            myIdentity: attempt.identity,
            peerPublicKeyBase64: senderPub,
          );
          final msgKeyBytes = await _aesGcmDecryptBytes(
            ciphertextBase64: attempt.wrappedKey,
            ivBase64: attempt.wrapIv,
            key: pairKey,
          );
          final msgPlainBytes = await _aesGcmDecryptBytes(
            ciphertextBase64: ciphertext,
            ivBase64: msgIv,
            key: SecretKey(msgKeyBytes),
          );
          return utf8.decode(msgPlainBytes);
        } catch (_) {
          // Try next key/sender combination.
        }
      }
    }
    return null;
  }

  Future<String?> _decryptDirectCiphertext(
    AuthProvider authProvider, {
    required String myUserId,
    required List<_DeviceKeyRecord> keyring,
    required MessageResponse message,
    ConversationResponse? conversation,
    required bool forceRefreshKeys,
  }) async {
    final iv = message.encryptionIv?.trim();
    if (iv == null || iv.isEmpty) return null;

    String? peerUserId;
    if (message.senderId != myUserId) {
      peerUserId = message.senderId;
    } else {
      peerUserId = conversation?.members
          .where((m) => m.userId != myUserId)
          .map((m) => m.userId)
          .firstOrNull;
    }
    if (peerUserId == null || peerUserId.isEmpty) return null;

    final peerKey = await getPeerKey(
      authProvider,
      peerUserId,
      expectedVersion: (!forceRefreshKeys && message.senderId != myUserId)
          ? message.senderKeyVersion
          : null,
      forceRefresh: forceRefreshKeys,
    );
    if (peerKey == null || peerKey.identityPublicKey.isEmpty) return null;

    for (final identity in keyring) {
      try {
        final aesKey = await _derivePairwiseAesKey(
          myIdentity: identity,
          peerPublicKeyBase64: peerKey.identityPublicKey,
        );
        final plainBytes = await _aesGcmDecryptBytes(
          ciphertextBase64: message.content,
          ivBase64: iv,
          key: aesKey,
        );
        return utf8.decode(plainBytes);
      } catch (_) {
        // Try next key in keyring.
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 6. Multi-Device Encrypted Key Sync (over STOMP /app/signal/$userId)
  // ---------------------------------------------------------------------------

  Future<_DeviceKeyRecord?> _validatedRecordFromBase64({
    required String privB64,
    required String pubB64,
    required int keyVersion,
  }) async {
    final cleanPriv = privB64.trim();
    final cleanPub = pubB64.trim();
    if (cleanPriv.isEmpty || cleanPub.isEmpty) return null;
    try {
      final privBytes = base64Decode(cleanPriv);
      final pubBytes = base64Decode(cleanPub);
      if (privBytes.length != 32 || pubBytes.length != 32) return null;
      final keyPair = await _x25519.newKeyPairFromSeed(privBytes);
      final derivedPub = await keyPair.extractPublicKey();
      if (!listEquals(derivedPub.bytes, pubBytes)) {
        return null;
      }
      return _DeviceKeyRecord(
        keyPair: keyPair,
        publicKeyBase64: cleanPub,
        keyVersion: keyVersion,
      );
    } catch (_) {
      return null;
    }
  }

  bool _isWithinWindow(Map<String, DateTime> map, String key) {
    final ts = map[key];
    if (ts == null) return false;
    if (DateTime.now().difference(ts) > _syncApprovalWindow) {
      map.remove(key);
      return false;
    }
    return true;
  }

  Future<Map<String, dynamic>?> buildKeySyncRequest(
    AuthProvider authProvider, {
    required String deviceId,
    String? deviceName,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty || deviceId.isEmpty) return null;
    final keyring = await _loadOrCreateKeyring(userId);
    if (keyring.isEmpty) return null;
    _outgoingSyncRequests['$userId:$deviceId'] = DateTime.now();
    final cleanName = deviceName?.trim();
    return {
      'type': 'E2EE_KEY_SYNC_REQUEST',
      'fromUserId': userId,
      'deviceId': deviceId,
      if (cleanName != null && cleanName.isNotEmpty) 'deviceName': cleanName,
      'publicKey': keyring.first.publicKeyBase64,
      'keyVersion': keyring.first.keyVersion,
    };
  }

  Future<KeySyncApprovalRequest?> parseKeySyncRequest(
    AuthProvider authProvider,
    Map<String, dynamic> msg, {
    required String myDeviceId,
    Duration ttl = const Duration(minutes: 2),
    DateTime? now,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty || myDeviceId.isEmpty) return null;

    final rawType = msg['type']?.toString().toUpperCase();
    if (rawType != 'E2EE_KEY_SYNC_REQUEST') return null;

    final fromUser = msg['fromUserId']?.toString().trim() ?? '';
    final senderDeviceId = msg['deviceId']?.toString().trim() ?? '';
    if (fromUser != userId ||
        senderDeviceId.isEmpty ||
        senderDeviceId == myDeviceId) {
      return null;
    }

    final requesterPub = msg['publicKey']?.toString().trim() ?? '';
    if (requesterPub.isEmpty) return null;
    try {
      if (base64Decode(requesterPub).length != 32) return null;
    } catch (_) {
      return null;
    }

    final fingerprint = await computePublicKeyFingerprint(requesterPub);
    final rawName = msg['deviceName']?.toString().trim();
    final receivedAt = now ?? DateTime.now();
    return KeySyncApprovalRequest(
      requesterUserId: userId,
      deviceId: senderDeviceId,
      deviceName: (rawName != null && rawName.isNotEmpty) ? rawName : null,
      publicKey: requesterPub,
      keyVersion:
          msg['keyVersion'] is num ? (msg['keyVersion'] as num).toInt() : 1,
      fingerprint: fingerprint,
      receivedAt: receivedAt,
      expiresAt: receivedAt.add(ttl),
    );
  }

  /// Encrypts the local private keyring for [request] ONLY after explicit user
  /// approval, and remembers the requester public key only after bundle
  /// generation succeeds.
  Future<Map<String, dynamic>?> approveAndBuildKeySyncBundle(
    AuthProvider authProvider, {
    required KeySyncApprovalRequest request,
    required String myDeviceId,
    DateTime? now,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty ||
        myDeviceId.isEmpty ||
        request.requesterUserId != userId ||
        request.deviceId == myDeviceId ||
        request.isExpiredAt(now)) {
      return null;
    }
    final bundle = await _encryptKeyBundleForPeer(
      userId: userId,
      myDeviceId: myDeviceId,
      targetDeviceId: request.deviceId,
      targetPublicKey: request.publicKey,
      replyBack: true,
    );
    if (bundle == null) return null;
    _approvedSyncTargets['$userId:$myDeviceId:${request.publicKey}'] =
        DateTime.now();
    await _rememberSiblingPublicKey(userId, request.publicKey);
    return bundle;
  }

  Future<Map<String, dynamic>?> _encryptKeyBundleForPeer({
    required String userId,
    required String myDeviceId,
    required String targetDeviceId,
    required String targetPublicKey,
    required bool replyBack,
  }) async {
    final keyring = await _loadOrCreateKeyring(userId);
    if (keyring.isEmpty || targetPublicKey.isEmpty) return null;
    final myIdentity = keyring.first;
    final siblingPubs = await _loadSiblingPublicKeys(userId);

    final serializedKeys = <Map<String, dynamic>>[];
    for (final rec in keyring) {
      final privBytes = await rec.keyPair.extractPrivateKeyBytes();
      serializedKeys.add({
        'priv': base64Encode(privBytes),
        'pub': rec.publicKeyBase64,
        'kv': rec.keyVersion,
      });
    }

    final bundleJson = jsonEncode({
      'keys': serializedKeys,
      'siblingPubs': siblingPubs.toList(),
    });
    final transportKey = await _derivePairwiseAesKey(
      myIdentity: myIdentity,
      peerPublicKeyBase64: targetPublicKey,
    );
    final encrypted = await _aesGcmEncryptBytes(
      utf8.encode(bundleJson),
      transportKey,
    );

    return {
      'type': 'E2EE_KEY_SYNC_BUNDLE',
      'fromUserId': userId,
      'deviceId': myDeviceId,
      'targetDeviceId': targetDeviceId,
      'senderPublicKey': myIdentity.publicKeyBase64,
      'iv': encrypted.ivBase64,
      'ciphertext': encrypted.ciphertextBase64,
      'replyBack': replyBack,
    };
  }

  Future<({bool keysImported, Map<String, dynamic>? replyPayload})>
      handleKeySyncSignal(
    AuthProvider authProvider,
    Map<String, dynamic> msg, {
    required String myDeviceId,
    bool approveKeySyncRequest = false,
  }) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty || myDeviceId.isEmpty) {
      return (keysImported: false, replyPayload: null);
    }

    final fromUser = msg['fromUserId']?.toString().trim() ?? '';
    final senderDeviceId = msg['deviceId']?.toString().trim() ?? '';
    if (fromUser != userId ||
        senderDeviceId.isEmpty ||
        senderDeviceId == myDeviceId) {
      return (keysImported: false, replyPayload: null);
    }

    final rawType = msg['type']?.toString().toUpperCase();
    if (rawType == 'E2EE_KEY_SYNC_REQUEST') {
      if (!approveKeySyncRequest) {
        return (keysImported: false, replyPayload: null);
      }
      final approvedReq = await parseKeySyncRequest(
        authProvider,
        msg,
        myDeviceId: myDeviceId,
      );
      if (approvedReq == null) {
        return (keysImported: false, replyPayload: null);
      }
      final reply = await approveAndBuildKeySyncBundle(
        authProvider,
        request: approvedReq,
        myDeviceId: myDeviceId,
      );
      return (keysImported: false, replyPayload: reply);
    }

    if (rawType == 'E2EE_KEY_SYNC_BUNDLE') {
      final targetDev = msg['targetDeviceId']?.toString().trim() ?? '';
      if (targetDev.isNotEmpty && targetDev != myDeviceId) {
        return (keysImported: false, replyPayload: null);
      }
      final senderPub = msg['senderPublicKey']?.toString().trim() ?? '';
      final iv = msg['iv']?.toString().trim() ?? '';
      final ciphertext = msg['ciphertext']?.toString().trim() ?? '';
      if (senderPub.isEmpty || iv.isEmpty || ciphertext.isEmpty) {
        return (keysImported: false, replyPayload: null);
      }

      final hasOutgoingRequest = _isWithinWindow(
        _outgoingSyncRequests,
        '$userId:$myDeviceId',
      );
      final isApprovedPeer = _isWithinWindow(
        _approvedSyncTargets,
        '$userId:$myDeviceId:$senderPub',
      );
      if (!hasOutgoingRequest && !isApprovedPeer) {
        return (keysImported: false, replyPayload: null);
      }

      final keyring = await _loadOrCreateKeyring(userId);
      if (keyring.isEmpty) {
        return (keysImported: false, replyPayload: null);
      }

      List<int>? plainBytes;
      for (final rec in keyring) {
        try {
          final transportKey = await _derivePairwiseAesKey(
            myIdentity: rec,
            peerPublicKeyBase64: senderPub,
          );
          plainBytes = await _aesGcmDecryptBytes(
            ciphertextBase64: ciphertext,
            ivBase64: iv,
            key: transportKey,
          );
          break;
        } catch (_) {}
      }
      if (plainBytes == null) {
        return (keysImported: false, replyPayload: null);
      }

      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is! Map<String, dynamic>) {
        return (keysImported: false, replyPayload: null);
      }

      await _rememberSiblingPublicKey(userId, senderPub);

      final incomingKeys = (decoded['keys'] as List?) ?? const [];
      final updatedRing = List<_DeviceKeyRecord>.from(keyring);
      final knownPubs = updatedRing.map((r) => r.publicKeyBase64).toSet();
      var importedNew = false;

      for (final item in incomingKeys.whereType<Map>()) {
        final priv = item['priv']?.toString() ?? '';
        final pub = item['pub']?.toString() ?? '';
        final kv = item['kv'] is num ? (item['kv'] as num).toInt() : 1;
        final validated = await _validatedRecordFromBase64(
          privB64: priv,
          pubB64: pub,
          keyVersion: kv,
        );
        if (validated == null) continue;
        await _rememberSiblingPublicKey(userId, validated.publicKeyBase64);
        if (knownPubs.add(validated.publicKeyBase64)) {
          updatedRing.add(validated);
          importedNew = true;
        }
      }

      final siblingList = (decoded['siblingPubs'] as List?) ?? const [];
      for (final pub in siblingList) {
        final normalized = pub.toString().trim();
        if (normalized.isEmpty) continue;
        try {
          if (base64Decode(normalized).length == 32) {
            await _rememberSiblingPublicKey(userId, normalized);
          }
        } catch (_) {}
      }

      if (importedNew) {
        // Keep whichever key is currently registered on the server active when
        // present in the merged keyring, otherwise retain our active key.
        var active = updatedRing.first;
        final serverKey = await getPeerKey(authProvider, userId);
        if (serverKey != null) {
          final match = updatedRing
              .where((r) => r.publicKeyBase64 == serverKey.identityPublicKey)
              .firstOrNull;
          if (match != null) active = match;
        }
        await _persistKeyring(userId, updatedRing, active: active);
      }

      Map<String, dynamic>? reply;
      if (msg['replyBack'] == true &&
          _isWithinWindow(_outgoingSyncRequests, '$userId:$myDeviceId')) {
        _outgoingSyncRequests.remove('$userId:$myDeviceId');
        reply = await _encryptKeyBundleForPeer(
          userId: userId,
          myDeviceId: myDeviceId,
          targetDeviceId: senderDeviceId,
          targetPublicKey: senderPub,
          replyBack: false,
        );
      } else if (isApprovedPeer) {
        _approvedSyncTargets.remove('$userId:$myDeviceId:$senderPub');
      }

      return (keysImported: importedNew, replyPayload: reply);
    }

    return (keysImported: false, replyPayload: null);
  }

  Future<List<MessageResponse>> decryptMessages(
    AuthProvider authProvider,
    List<MessageResponse> messages, {
    ConversationResponse? conversation,
  }) async {
    if (messages.isEmpty) return messages;
    return Future.wait(
      messages.map(
        (m) => decryptMessage(authProvider, m, conversation: conversation),
      ),
    );
  }
}
