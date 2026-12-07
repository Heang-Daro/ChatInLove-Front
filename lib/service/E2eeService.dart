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

class PeerE2eeKey {
  final String userId;
  final String identityPublicKey;
  final int keyVersion;
  final String algorithm;

  const PeerE2eeKey({
    required this.userId,
    required this.identityPublicKey,
    required this.keyVersion,
    required this.algorithm,
  });

  factory PeerE2eeKey.fromJson(
    Map<String, dynamic> json, {
    String? fallbackUserId,
  }) {
    return PeerE2eeKey(
      userId: (json['userId'] ?? fallbackUserId ?? '').toString(),
      identityPublicKey: (json['identityPublicKey'] ?? '').toString(),
      keyVersion: json['keyVersion'] is num
          ? (json['keyVersion'] as num).toInt()
          : int.tryParse(json['keyVersion']?.toString() ?? '') ?? 1,
      algorithm:
          (json['algorithm'] ?? E2eeService.algorithmName).toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'identityPublicKey': identityPublicKey,
        'keyVersion': keyVersion,
        'algorithm': algorithm,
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
class E2eeService {
  E2eeService._();

  static final E2eeService instance = E2eeService._();

  static const String algorithmName = 'X25519-AES-GCM';
  static const int _gcmTagLength = 16;
  static const Duration _timeout = Duration(seconds: 12);
  static const Duration _missingKeyRetryCooldown = Duration(seconds: 60);

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  final X25519 _x25519 = X25519();
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final Map<String, _DeviceKeyRecord> _identityCache = {};
  final Map<String, Future<void>> _inFlightUploads = {};
  final Map<String, PeerE2eeKey> _peerKeyCache = {};
  final Map<String, DateTime> _missingPeerKeysAt = {};
  final Map<String, Future<PeerE2eeKey?>> _inFlightPeerFetch = {};
  final Map<String, SecretKey> _derivedKeyCache = {};
  final Map<String, String> _decryptedTextCache = {};

  static String _privStorageKey(String userId) => 'e2ee_x25519_priv_$userId';
  static String _pubStorageKey(String userId) => 'e2ee_x25519_pub_$userId';
  static String _verPrefsKey(String userId) => 'e2ee_key_version_$userId';
  static String _uploadedPubPrefsKey(String userId) =>
      'e2ee_uploaded_pub_$userId';
  static String _peerCachePrefsKey(String userId) => 'e2ee_peer_key_$userId';

  void clearMemoryCaches() {
    _identityCache.clear();
    _peerKeyCache.clear();
    _missingPeerKeysAt.clear();
    _derivedKeyCache.clear();
    _decryptedTextCache.clear();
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

  Future<_DeviceKeyRecord?> _loadOrCreateIdentityKey(String userId) async {
    if (userId.isEmpty) return null;
    final cached = _identityCache[userId];
    if (cached != null) return cached;

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedVer = prefs.getInt(_verPrefsKey(userId)) ?? 1;

      String? privB64;
      String? pubB64;
      try {
        privB64 = await _secureStorage.read(key: _privStorageKey(userId));
        pubB64 = await _secureStorage.read(key: _pubStorageKey(userId));
      } catch (e) {
        debugPrint('[E2EE] SecureStorage read fallback error: $e');
      }

      if (privB64 != null &&
          privB64.isNotEmpty &&
          pubB64 != null &&
          pubB64.isNotEmpty) {
        final privBytes = base64Decode(privB64);
        final pubBytes = base64Decode(pubB64);
        final keyPair = SimpleKeyPairData(
          privBytes,
          publicKey: SimplePublicKey(pubBytes, type: KeyPairType.x25519),
          type: KeyPairType.x25519,
        );
        final record = _DeviceKeyRecord(
          keyPair: keyPair,
          publicKeyBase64: pubB64,
          keyVersion: savedVer,
        );
        _identityCache[userId] = record;
        return record;
      }

      final keyPair = await _x25519.newKeyPair();
      final privBytes = await keyPair.extractPrivateKeyBytes();
      final pubKey = await keyPair.extractPublicKey();
      final newPrivB64 = base64Encode(privBytes);
      final newPubB64 = base64Encode(pubKey.bytes);

      try {
        await _secureStorage.write(
          key: _privStorageKey(userId),
          value: newPrivB64,
        );
        await _secureStorage.write(
          key: _pubStorageKey(userId),
          value: newPubB64,
        );
      } catch (e) {
        debugPrint('[E2EE] SecureStorage write error: $e');
      }

      final record = _DeviceKeyRecord(
        keyPair: keyPair,
        publicKeyBase64: newPubB64,
        keyVersion: savedVer,
      );
      _identityCache[userId] = record;
      return record;
    } catch (e) {
      debugPrint('[E2EE] Failed to load or create identity key: $e');
      return null;
    }
  }

  /// Ensures this device has an X25519 key pair in secure storage and its
  /// public key is registered with `PUT /api/e2ee/keys/me`.
  Future<void> ensureIdentityKeyUploaded(AuthProvider authProvider) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty || authProvider.accessToken == null) return;

    final inFlight = _inFlightUploads[userId];
    if (inFlight != null) {
      await inFlight;
      return;
    }

    final future = () async {
      final identity = await _loadOrCreateIdentityKey(userId);
      if (identity == null) return;

      final prefs = await SharedPreferences.getInstance();
      final uploadedPub = prefs.getString(_uploadedPubPrefsKey(userId));
      if (uploadedPub == identity.publicKeyBase64) return;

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
          await prefs.setString(
            _uploadedPubPrefsKey(userId),
            identity.publicKeyBase64,
          );
          await prefs.setInt(_verPrefsKey(userId), version);
          _identityCache[userId] = _DeviceKeyRecord(
            keyPair: identity.keyPair,
            publicKeyBase64: identity.publicKeyBase64,
            keyVersion: version,
          );
          debugPrint('[E2EE] Uploaded identity public key (v$version).');
        } else {
          debugPrint(
            '[E2EE] Key upload returned ${response.statusCode}: ${response.body}',
          );
        }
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

  // ---------------------------------------------------------------------------
  // 2. Peer Key Fetch & Batch Cache
  // ---------------------------------------------------------------------------

  Future<PeerE2eeKey?> getPeerKey(
    AuthProvider authProvider,
    String userId, {
    int? expectedVersion,
  }) async {
    final uid = userId.trim();
    if (uid.isEmpty) return null;

    final mem = _peerKeyCache[uid];
    if (mem != null &&
        mem.identityPublicKey.isNotEmpty &&
        (expectedVersion == null || mem.keyVersion == expectedVersion)) {
      return mem;
    }

    if (expectedVersion == null) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_peerCachePrefsKey(uid));
      if (raw != null && raw.isNotEmpty) {
        try {
          final parsed = PeerE2eeKey.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
            fallbackUserId: uid,
          );
          if (parsed.identityPublicKey.isNotEmpty) {
            _peerKeyCache[uid] = parsed;
            return parsed;
          }
        } catch (_) {}
      }
    }

    final missedAt = _missingPeerKeysAt[uid];
    if (expectedVersion == null &&
        missedAt != null &&
        DateTime.now().difference(missedAt) < _missingKeyRetryCooldown) {
      return null;
    }

    final cacheKey = '$uid:${expectedVersion ?? 'latest'}';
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
          final key = PeerE2eeKey.fromJson(decoded, fallbackUserId: uid);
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
      return null;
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
    List<String> userIds,
  ) async {
    final result = <String, PeerE2eeKey>{};
    final toFetch = <String>[];

    for (final id in userIds.map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      final cached = _peerKeyCache[id];
      if (cached != null && cached.identityPublicKey.isNotEmpty) {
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

        void storeEntry(PeerE2eeKey key) {
          if (key.userId.isEmpty || key.identityPublicKey.isEmpty) return;
          _peerKeyCache[key.userId] = key;
          _missingPeerKeysAt.remove(key.userId);
          result[key.userId] = key;
          prefs.setString(_peerCachePrefsKey(key.userId), jsonEncode(key.toJson()));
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

    final myIdentity = await _loadOrCreateIdentityKey(myUserId);
    if (myIdentity == null) return null;

    final recipientKey = await getPeerKey(authProvider, recipientUserId);
    if (recipientKey == null || recipientKey.identityPublicKey.isEmpty) {
      return null;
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
  }) async {
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty) return null;

    final myIdentity = await _loadOrCreateIdentityKey(myUserId);
    if (myIdentity == null) return null;

    final targets = {...memberUserIds, myUserId}.toList();
    final batchKeys = await getBatchKeys(authProvider, targets);
    if (batchKeys.isEmpty) return null;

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

      // Ensure sender can always decrypt their own group message even if
      // backend batch lookup didn't echo myUserId.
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

      final envelope = jsonEncode({
        'v': 1,
        'alg': 'X25519-AES-GCM-GROUP',
        'senderKeyVersion': myIdentity.keyVersion,
        'iv': msgEncrypted.ivBase64,
        'ciphertext': msgEncrypted.ciphertextBase64,
        'keys': wrappedKeys,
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
    if (!message.isEncrypted || message.type != MessageType.TEXT) {
      return message;
    }
    final myUserId = authProvider.currentUserId?.trim() ?? '';
    if (myUserId.isEmpty) return message;

    final cachedPlain = getCachedPlaintext(myUserId, message);
    if (cachedPlain != null) {
      return message.copyWith(decryptedContent: cachedPlain);
    }

    final myIdentity = await _loadOrCreateIdentityKey(myUserId);
    if (myIdentity == null) return message;

    try {
      final rawContent = message.content.trim();
      String? plaintext;

      if (rawContent.startsWith('{')) {
        // Possible group envelope JSON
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
            myIdentity: myIdentity,
            message: message,
            envelope: envelope,
          );
        }
      }

      plaintext ??= await _decryptDirectCiphertext(
        authProvider,
        myUserId: myUserId,
        myIdentity: myIdentity,
        message: message,
        conversation: conversation,
      );

      if (plaintext != null) {
        rememberPlaintext(myUserId, message, plaintext);
        return message.copyWith(decryptedContent: plaintext);
      }
    } catch (e) {
      debugPrint('[E2EE] Decrypt error on message ${message.id}: $e');
    }
    return message;
  }

  Future<String?> _decryptGroupEnvelope(
    AuthProvider authProvider, {
    required String myUserId,
    required _DeviceKeyRecord myIdentity,
    required MessageResponse message,
    required Map<String, dynamic> envelope,
  }) async {
    final keysMap = envelope['keys'];
    if (keysMap is! Map) return null;
    final myEntryRaw = keysMap[myUserId];
    if (myEntryRaw is! Map) return null;

    final wrapIv = myEntryRaw['iv']?.toString();
    final wrappedKey = myEntryRaw['k']?.toString();
    final msgIv = (envelope['iv'] ?? message.encryptionIv)?.toString();
    final ciphertext = envelope['ciphertext']?.toString();
    if (wrapIv == null ||
        wrappedKey == null ||
        msgIv == null ||
        ciphertext == null) {
      return null;
    }

    String? senderPub;
    if (message.senderId == myUserId) {
      senderPub = myIdentity.publicKeyBase64;
    } else {
      final senderKey = await getPeerKey(
        authProvider,
        message.senderId,
        expectedVersion: message.senderKeyVersion,
      );
      senderPub = senderKey?.identityPublicKey;
    }
    if (senderPub == null || senderPub.isEmpty) return null;

    final pairKey = await _derivePairwiseAesKey(
      myIdentity: myIdentity,
      peerPublicKeyBase64: senderPub,
    );
    final msgKeyBytes = await _aesGcmDecryptBytes(
      ciphertextBase64: wrappedKey,
      ivBase64: wrapIv,
      key: pairKey,
    );
    final msgPlainBytes = await _aesGcmDecryptBytes(
      ciphertextBase64: ciphertext,
      ivBase64: msgIv,
      key: SecretKey(msgKeyBytes),
    );
    return utf8.decode(msgPlainBytes);
  }

  Future<String?> _decryptDirectCiphertext(
    AuthProvider authProvider, {
    required String myUserId,
    required _DeviceKeyRecord myIdentity,
    required MessageResponse message,
    ConversationResponse? conversation,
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
      expectedVersion:
          message.senderId != myUserId ? message.senderKeyVersion : null,
    );
    if (peerKey == null || peerKey.identityPublicKey.isEmpty) return null;

    final aesKey = await _derivePairwiseAesKey(
      myIdentity: myIdentity,
      peerPublicKeyBase64: peerKey.identityPublicKey,
    );
    final plainBytes = await _aesGcmDecryptBytes(
      ciphertextBase64: message.content,
      ivBase64: iv,
      key: aesKey,
    );
    return utf8.decode(plainBytes);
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
