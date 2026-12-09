import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stomp_dart_client/stomp_frame.dart';

import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/screen/HomeScreen.dart';
import 'package:love_in_chat/screen/message/ConversationBody.dart';
import 'package:love_in_chat/service/E2eeService.dart';

class _TestAuthProvider extends AuthProvider {
  _TestAuthProvider(this._userId);

  final String _userId;

  @override
  String? get currentUserId => _userId;

  @override
  String? get accessToken => 'token-$_userId';

  @override
  bool get isAuthenticated => true;

  @override
  Future<bool> refreshAccessToken({bool force = false}) async => true;

  @override
  Future<http.Response> authorizedRequest(
    Future<http.Response> Function(String token) send,
  ) async {
    return send('token-$_userId');
  }
}

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> values = {};
  bool throwOnRead = false;
  bool throwOnWrite = false;
  int readCalls = 0;
  int writeCalls = 0;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readCalls++;
    if (throwOnRead) {
      throw Exception('Simulated Keystore read failure');
    }
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCalls++;
    if (throwOnWrite) {
      throw Exception('Simulated Keystore write failure');
    }
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

class _RecordedHttpCall {
  final String method;
  final String path;
  final String body;

  const _RecordedHttpCall(this.method, this.path, this.body);
}

class _FakeBackend {
  final Map<String, Map<String, dynamic>> keysByUser = {};
  final List<_RecordedHttpCall> requests = [];
  ConversationResponse? conversationForGet;
  int? nextPostStatus;
  Map<String, dynamic>? nextPostBody;
  int? nextPutStatus;
  Map<String, dynamic>? nextPutBody;
  bool uploadEndpointOk = true;
  int _seq = 1;

  MockClient createClient() {
    return MockClient((request) async {
      final path = request.url.path;
      final bodyText = request.bodyBytes.isEmpty
          ? ''
          : utf8.decode(request.bodyBytes, allowMalformed: true);
      requests.add(_RecordedHttpCall(request.method, path, bodyText));

      if (request.method == 'PUT' && path == '/api/e2ee/keys/me') {
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        final token = request.headers['Authorization'] ?? '';
        final userId = token.replaceFirst('Bearer token-', '');
        final prev = keysByUser[userId];
        final prevVer = (prev?['keyVersion'] as int?) ?? 0;
        final nextVer = prev?['identityPublicKey'] == decoded['identityPublicKey']
            ? (prevVer == 0 ? 1 : prevVer)
            : prevVer + 1;
        final stored = {
          'userId': userId,
          'identityPublicKey': decoded['identityPublicKey'],
          'keyVersion': nextVer,
          'algorithm': decoded['algorithm'] ?? E2eeService.algorithmName,
        };
        keysByUser[userId] = stored;
        return http.Response(jsonEncode(stored), 200);
      }

      if (request.method == 'GET' && path.startsWith('/api/e2ee/keys/')) {
        if (path == '/api/e2ee/keys/batch') {
          final raw = request.url.queryParameters['userIds'] ?? '';
          final list = <Map<String, dynamic>>[];
          for (final id in raw.split(',').where((e) => e.trim().isNotEmpty)) {
            final k = keysByUser[id.trim()];
            if (k != null) list.add(k);
          }
          return http.Response(jsonEncode(list), 200);
        }
        final userId = path.split('/').last;
        final k = keysByUser[userId];
        if (k == null) return http.Response('Not found', 404);
        return http.Response(jsonEncode(k), 200);
      }

      if (request.method == 'GET' && path == '/api/conversations') {
        final content = conversationForGet != null
            ? [_conversationJson(conversationForGet!)]
            : const <Map<String, dynamic>>[];
        return http.Response(jsonEncode({'content': content}), 200);
      }

      if (request.method == 'GET' &&
          path.startsWith('/api/conversations/') &&
          !path.endsWith('/messages')) {
        final id = path.split('/').last;
        if (conversationForGet != null && conversationForGet!.id == id) {
          return http.Response(
            jsonEncode(_conversationJson(conversationForGet!)),
            200,
          );
        }
        return http.Response('Not found', 404);
      }

      if (request.method == 'POST' && path == '/api/files/upload') {
        if (!uploadEndpointOk) return http.Response('Upload error', 500);
        return http.Response(
          jsonEncode({
            'fileUrl': '/api/media/files/opaque-obj-1',
            'url': '/api/media/files/opaque-obj-1',
            'isEncrypted': true,
          }),
          200,
        );
      }

      if (request.method == 'POST' && path.endsWith('/messages')) {
        if (nextPostStatus != null) {
          final status = nextPostStatus!;
          final body = nextPostBody ?? {'error': 'REJECTED'};
          nextPostStatus = null;
          nextPostBody = null;
          return http.Response(jsonEncode(body), status);
        }
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        final convId = path.split('/')[3];
        final token = request.headers['Authorization'] ?? '';
        final senderId = token.replaceFirst('Bearer token-', '');
        final msg = {
          'id': 'srv-${_seq++}',
          'conversationId': convId,
          'senderId': senderId,
          'senderUsername': senderId,
          'type': decoded['messageType'] ?? 'TEXT',
          'content': decoded['content'] ?? '',
          'isRead': false,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'isEncrypted': decoded['isEncrypted'] ?? false,
          'encryptionAlgorithm': decoded['encryptionAlgorithm'],
          'senderKeyVersion': decoded['senderKeyVersion'],
          'encryptionIv': decoded['encryptionIv'],
        };
        return http.Response(jsonEncode(msg), 201);
      }

      if (request.method == 'PUT' && path.startsWith('/api/conversations/messages/')) {
        if (nextPutStatus != null) {
          final status = nextPutStatus!;
          final body = nextPutBody ?? {'error': 'REJECTED'};
          nextPutStatus = null;
          nextPutBody = null;
          return http.Response(jsonEncode(body), status);
        }
        final msgId = path.split('/').last;
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'id': msgId,
            'conversationId': conversationForGet?.id ?? 'conv-1',
            'senderId': 'user-a',
            'senderUsername': 'user-a',
            'type': 'TEXT',
            'content': decoded['content'] ?? '',
            'isRead': false,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'editedAt': DateTime.now().toUtc().toIso8601String(),
            'isEncrypted': decoded['isEncrypted'] ?? false,
            'encryptionAlgorithm': decoded['encryptionAlgorithm'],
            'senderKeyVersion': decoded['senderKeyVersion'],
            'encryptionIv': decoded['encryptionIv'],
          }),
          200,
        );
      }

      return http.Response('Unhandled: ${request.method} $path', 404);
    });
  }

  Map<String, dynamic> _conversationJson(ConversationResponse conv) => {
        'id': conv.id,
        'type': conv.type.name,
        'members': conv.members.map((m) => m.toJson()).toList(),
        'status': 'ACCEPTED',
      };
}

ConversationResponse _privateConv(
  String id,
  String userA,
  String userB, {
  bool peerIsBot = false,
}) {
  return ConversationResponse(
    id: id,
    type: ConversationType.PRIVATE,
    members: [
      ConversationMemberResponse(userId: userA, username: userA, role: 'MEMBER'),
      ConversationMemberResponse(
        userId: userB,
        username: userB,
        role: 'MEMBER',
        isBot: peerIsBot,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSecureStorage storageA;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    E2eeService.instance.clearKeySyncSessions();
    storageA = _FakeSecureStorage();
    E2eeService.instance.debugSetSecureStorage(storageA);
  });

  tearDown(() {
    E2eeService.instance.debugSetSecureStorage(null);
    E2eeService.instance.clearKeySyncSessions();
  });

  group('Task F4 - Key storage errors never rotate identity keys', () {
    test('read failure throws E2eeKeyStorageException without generating or uploading keys', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      storageA.throwOnRead = true;

      await http.runWithClient(() async {
        await expectLater(
          E2eeService.instance.ensureIdentityKeyUploaded(authA),
          throwsA(
            isA<E2eeKeyStorageException>().having(
              (e) => e.isReadError,
              'isReadError',
              isTrue,
            ),
          ),
        );

        expect(storageA.writeCalls, equals(0));
        expect(
          server.requests.where((r) => r.path == '/api/e2ee/keys/me'),
          isEmpty,
        );
        expect(server.keysByUser.containsKey('user-a'), isFalse);

        // Once read recovers, a clean empty storage initializes normally.
        storageA.throwOnRead = false;
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final firstPub = server.keysByUser['user-a']?['identityPublicKey'];
        expect(firstPub, isNotNull);

        // Transient read failure on a subsequent cold load does NOT rotate key.
        E2eeService.instance.clearMemoryCaches();
        storageA.throwOnRead = true;
        await expectLater(
          E2eeService.instance.ensureIdentityKeyUploaded(authA, forceReclaim: true),
          throwsA(isA<E2eeKeyStorageException>()),
        );
        expect(
          server.keysByUser['user-a']?['identityPublicKey'],
          equals(firstPub),
        );
      }, () => client);
    });

    test('write failure propagates E2eeKeyStorageException and aborts key upload', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      storageA.throwOnWrite = true;

      await http.runWithClient(() async {
        await expectLater(
          E2eeService.instance.ensureIdentityKeyUploaded(authA),
          throwsA(
            isA<E2eeKeyStorageException>().having(
              (e) => e.isReadError,
              'isReadError',
              isFalse,
            ),
          ),
        );
        expect(
          server.requests.where((r) => r.path == '/api/e2ee/keys/me'),
          isEmpty,
        );
      }, () => client);
    });

    test('ConversationProvider sets e2eeKeyStorageError, blocks sends, and recovers on retryE2eeKeyStorage', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final conv = _privateConv('conv-f4', 'user-a', 'user-b');

      await http.runWithClient(() async {
        final storageB = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(storageB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);

        E2eeService.instance.debugSetSecureStorage(storageA);
        storageA.throwOnRead = true;

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);

        final okFirst = await provider.sendMessage(
          authA,
          conv.id,
          'Blocked by keystore error',
        );
        expect(okFirst, isFalse);
        expect(provider.e2eeKeyStorageError, isTrue);
        expect(
          server.requests.where((r) => r.path.endsWith('/messages')),
          isEmpty,
        );

        // Even while storage recovers underneath, sends remain blocked until retry clears flag.
        storageA.throwOnRead = false;
        final okWhileFlagSet = await provider.sendMessage(
          authA,
          conv.id,
          'Still paused',
        );
        expect(okWhileFlagSet, isFalse);
        expect(
          server.requests.where((r) => r.path.endsWith('/messages')),
          isEmpty,
        );

        final retried = await provider.retryE2eeKeyStorage(authA);
        expect(retried, isTrue);
        expect(provider.e2eeKeyStorageError, isFalse);

        final okAfterRetry = await provider.sendMessage(
          authA,
          conv.id,
          'Delivered encrypted',
        );
        expect(okAfterRetry, isTrue);
        final sentPost = server.requests.lastWhere(
          (r) => r.method == 'POST' && r.path.endsWith('/messages'),
        );
        final decoded = jsonDecode(sentPost.body) as Map<String, dynamic>;
        expect(decoded['isEncrypted'], isTrue);
      }, () => client);
    });
  });

  group('Task F1 - Fail closed on send encryption failure', () {
    test('text message without peer key makes zero POST requests and marks failed, then retrySendMessage succeeds', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final conv = _privateConv('conv-f1', 'user-a', 'user-b');

      await http.runWithClient(() async {
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);
        provider.debugSeedActiveMessages(conv.id, const []);

        final sent = await provider.sendMessage(authA, conv.id, 'Secret text');
        expect(sent, isFalse);
        expect(
          server.requests.where(
            (r) => r.method == 'POST' && r.path.endsWith('/messages'),
          ),
          isEmpty,
        );
        expect(provider.currentMessages.length, equals(1));
        expect(provider.currentMessages.first.isFailed, isTrue);
        final failedId = provider.currentMessages.first.id;

        // Peer publishes key -> retrySendMessage succeeds encrypted.
        final storageB = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(storageB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        E2eeService.instance.debugSetSecureStorage(storageA);
        E2eeService.instance.clearMemoryCaches();

        final retried = await provider.retrySendMessage(authA, failedId);
        expect(retried, isTrue);
        final postReq = server.requests.singleWhere(
          (r) => r.method == 'POST' && r.path.endsWith('/messages'),
        );
        final decoded = jsonDecode(postReq.body) as Map<String, dynamic>;
        expect(decoded['isEncrypted'], isTrue);
        expect(decoded['content'], isNot(contains('Secret text')));
      }, () => client);
    });

    test('missing local conv resolves via GET; if still unknown, fails closed without POST', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      await http.runWithClient(() async {
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);

        // Unknown conversation -> single GET & fetchConversations -> still missing -> fails closed.
        final failed = await provider.sendMessage(
          authA,
          'conv-unknown',
          'Never leaked',
        );
        expect(failed, isFalse);
        expect(
          server.requests.where(
            (r) => r.method == 'POST' && r.path.endsWith('/messages'),
          ),
          isEmpty,
        );

        // Now server returns the conversation on single GET (non-bot, peer has key).
        final storageB = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(storageB);
        final authB = _TestAuthProvider('user-b');
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        E2eeService.instance.debugSetSecureStorage(storageA);
        E2eeService.instance.clearMemoryCaches();

        server.conversationForGet = _privateConv(
          'conv-resolved',
          'user-a',
          'user-b',
        );
        final ok = await provider.sendMessage(
          authA,
          'conv-resolved',
          'Loaded & encrypted',
        );
        expect(ok, isTrue);
        final postReq = server.requests.singleWhere(
          (r) => r.method == 'POST' && r.path.endsWith('/messages'),
        );
        expect(jsonDecode(postReq.body)['isEncrypted'], isTrue);
      }, () => client);
    });

    test('media path never sends cleartext descriptor when encryption returns null', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final conv = _privateConv('conv-media', 'user-a', 'user-b');

      await http.runWithClient(() async {
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);
        provider.debugSeedActiveMessages(conv.id, const []);

        // Direct sendMessage with forceE2eeEncrypt: true (media descriptor payload)
        final directMediaOk = await provider.sendMessage(
          authA,
          conv.id,
          '{"v":1,"aesKey":"SECRET_AES","iv":"SECRET_IV","mediaUrl":"/api/media/files/1"}',
          type: MessageType.IMAGE,
          forceE2eeEncrypt: true,
        );
        expect(directMediaOk, isFalse);
        expect(
          server.requests.where(
            (r) => r.method == 'POST' && r.path.endsWith('/messages'),
          ),
          isEmpty,
        );

        // Full uploadAndSendEncryptedMediaBytes flow with peer missing key
        final videoBytes = Uint8List.fromList(utf8.encode('video-payload-bytes'));
        final uploadMediaOk = await provider.uploadAndSendEncryptedMediaBytes(
          authA,
          conv.id,
          videoBytes,
          'clip.mp4',
          mediaType: MessageType.VIDEO,
        );
        expect(uploadMediaOk, isFalse);
        expect(
          server.requests.where((r) => r.path == '/api/files/upload'),
          isNotEmpty,
        );
        expect(
          server.requests.where(
            (r) => r.method == 'POST' && r.path.endsWith('/messages'),
          ),
          isEmpty,
        );
        expect(provider.currentMessages.first.isFailed, isTrue);
      }, () => client);
    });

    test('HTTP 400 E2EE_REQUIRED marks message failed with explicit reason and never retries in plaintext', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final conv = _privateConv('conv-400', 'user-a', 'user-b');

      await http.runWithClient(() async {
        final storageB = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(storageB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        E2eeService.instance.debugSetSecureStorage(storageA);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);
        provider.debugSeedActiveMessages(conv.id, const []);

        server.nextPostStatus = 400;
        server.nextPostBody = {
          'error': 'E2EE_REQUIRED',
          'message': 'Plaintext messages are disallowed',
        };

        final ok = await provider.sendMessage(authA, conv.id, 'Hello');
        expect(ok, isFalse);
        expect(
          provider.errorMessage,
          equals('Encryption required - message not sent'),
        );
        expect(provider.currentMessages.first.isFailed, isTrue);
        expect(
          provider.currentMessages.first.sendError,
          equals('Encryption required - message not sent'),
        );
        expect(
          server.requests
              .where((r) => r.method == 'POST' && r.path.endsWith('/messages'))
              .length,
          equals(1),
        );
      }, () => client);
    });

    test('bot conversation continues sending plaintext by design', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final botConv = _privateConv(
        'conv-bot',
        'user-a',
        'bot-1',
        peerIsBot: true,
      );

      await http.runWithClient(() async {
        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(botConv);

        final ok = await provider.sendMessage(authA, botConv.id, '/help');
        expect(ok, isTrue);
        final postReq = server.requests.singleWhere(
          (r) => r.method == 'POST' && r.path.endsWith('/messages'),
        );
        final decoded = jsonDecode(postReq.body) as Map<String, dynamic>;
        expect(decoded['isEncrypted'], isFalse);
        expect(decoded['content'], equals('/help'));
      }, () => client);
    });
  });

  group('Task F2 - editMessage never downgrades encrypted message', () {
    test('editMessage rolls back and skips PUT when encryption returns null', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final conv = _privateConv('conv-f2', 'user-a', 'user-b');
      final original = MessageResponse(
        id: 'msg-1',
        conversationId: conv.id,
        senderId: 'user-a',
        senderUsername: 'user-a',
        type: MessageType.TEXT,
        content: 'ORIGINAL_CIPHER',
        decryptedContent: 'Original secret',
        isRead: true,
        isEncrypted: true,
      );

      await http.runWithClient(() async {
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);
        provider.debugSeedActiveMessages(conv.id, [original]);

        final edited = await provider.editMessage(
          authA,
          'msg-1',
          'Updated plaintext must never leak',
        );
        expect(edited, isFalse);
        expect(provider.errorMessage, isNotNull);
        expect(
          server.requests.where((r) => r.method == 'PUT' && r.path.contains('/messages/')),
          isEmpty,
        );
        expect(
          provider.currentMessages.first.decryptedContent,
          equals('Original secret'),
        );
        expect(
          provider.currentMessages.first.content,
          equals('ORIGINAL_CIPHER'),
        );
      }, () => client);
    });
  });

  group('Task F3 - Key sync approval, fingerprint, expiry, rate limit, and key validation', () {
    test('request arrives -> no reply sent until approved; matching fingerprint and approve sends bundle; deny does not', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      final storageOld = _FakeSecureStorage();
      final storageNew = _FakeSecureStorage();
      String? currentDeviceStorage = 'old';

      void useStorage(String which) {
        currentDeviceStorage = which;
        E2eeService.instance.debugSetSecureStorage(
          which == 'old' ? storageOld : storageNew,
        );
      }

      await http.runWithClient(() async {
        // Old device initializes keypair.
        useStorage('old');
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final oldProvider = ConversationProvider();
        oldProvider.syncAuthSession(authA);
        oldProvider.conversations.add(_privateConv('c1', 'user-a', 'user-b'));
        final emittedSignals = <Map<String, dynamic>>[];
        oldProvider.debugKeySyncSignalObserver = (_, payload) {
          emittedSignals.add(payload);
        };

        // Decrypt failure on old/missing message does NOT auto-request sync.
        await oldProvider.retryDecryptPendingMessages(authA);
        expect(emittedSignals, isEmpty);

        // New device builds request via explicit restore action & computes own fingerprint.
        useStorage('new');
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final newFingerprint =
            await E2eeService.instance.getOwnPublicKeyFingerprint(authA);
        expect(
          RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}$')
              .hasMatch(newFingerprint!),
          isTrue,
        );
        final req = await E2eeService.instance.buildKeySyncRequest(
          authA,
          deviceId: 'new-device-1',
          deviceName: 'Pixel Test',
        );
        expect(req, isNotNull);

        // Switch back to old device and deliver request STOMP frame.
        useStorage('old');
        KeySyncApprovalRequest? capturedPromptReq;
        oldProvider.onKeySyncApprovalRequested = (r) async {
          capturedPromptReq = r;
          return false; // User denies first time.
        };

        await oldProvider.debugHandleKeySyncFrame(
          StompFrame(command: 'MESSAGE', body: jsonEncode(req)),
        );
        expect(capturedPromptReq, isNotNull);
        expect(capturedPromptReq!.fingerprint, equals(newFingerprint));
        expect(capturedPromptReq!.deviceName, equals('Pixel Test'));
        expect(emittedSignals, isEmpty);
        expect(oldProvider.pendingKeySyncRequest, isNull);
        final prefsAfterDeny = await SharedPreferences.getInstance();
        expect(
          prefsAfterDeny.getStringList('e2ee_sibling_pubs_user-a') ?? const [],
          isNot(contains(req!['publicKey'])),
        );

        // With cooldown elapsed, test explicit approval -> remembers sibling & sends bundle.
        oldProvider.debugKeySyncPromptCooldown = Duration.zero;
        oldProvider.onKeySyncApprovalRequested = (_) async => true;
        await oldProvider.debugHandleKeySyncFrame(
          StompFrame(command: 'MESSAGE', body: jsonEncode(req)),
        );
        expect(emittedSignals.length, equals(1));
        expect(emittedSignals.first['type'], equals('E2EE_KEY_SYNC_BUNDLE'));
        final prefsAfterApprove = await SharedPreferences.getInstance();
        expect(
          prefsAfterApprove.getStringList('e2ee_sibling_pubs_user-a'),
          contains(req['publicKey']),
        );
      }, () => client);
      expect(currentDeviceStorage, isNotNull);
    });

    test('request waits without handler until approvePendingKeySyncRequest, respects 2m expiry & 1/min rate limit', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      final storageOld = _FakeSecureStorage();
      final storageNew = _FakeSecureStorage();

      await http.runWithClient(() async {
        E2eeService.instance.debugSetSecureStorage(storageNew);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final newFingerprint =
            await E2eeService.instance.getOwnPublicKeyFingerprint(authA);
        final req = await E2eeService.instance.buildKeySyncRequest(
          authA,
          deviceId: 'req-dev',
          deviceName: 'Requester',
        );

        E2eeService.instance.debugSetSecureStorage(storageOld);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        final sent = <Map<String, dynamic>>[];
        provider.debugKeySyncSignalObserver = (_, p) => sent.add(p);

        // Request arrives with NO auto-reply handler -> held pending, 0 bundles emitted.
        await provider.debugHandleKeySyncFrame(
          StompFrame(command: 'MESSAGE', body: jsonEncode(req)),
        );
        expect(sent, isEmpty);
        expect(provider.pendingKeySyncRequest, isNotNull);
        expect(
          provider.pendingKeySyncRequest!.fingerprint,
          equals(newFingerprint),
        );

        // Rate limit: second incoming request within 1 minute is ignored.
        int promptCount = 0;
        provider.onKeySyncApprovalRequested = (_) async {
          promptCount++;
          return true;
        };
        final req2 = Map<String, dynamic>.from(req!)..['deviceId'] = 'req-dev-2';
        await provider.debugHandleKeySyncFrame(
          StompFrame(command: 'MESSAGE', body: jsonEncode(req2)),
        );
        expect(promptCount, equals(0));
        expect(sent, isEmpty);

        // Approve pending request -> bundle is sent.
        final approved = await provider.approvePendingKeySyncRequest(authA);
        expect(approved, isTrue);
        expect(sent.length, equals(1));
        expect(sent.first['type'], equals('E2EE_KEY_SYNC_BUNDLE'));

        // Expired request (> 2 minutes) is rejected cleanly.
        final oldTs = DateTime.now().subtract(const Duration(minutes: 3));
        final expiredReq = await E2eeService.instance.parseKeySyncRequest(
          authA,
          req,
          myDeviceId: 'old-dev',
          ttl: const Duration(minutes: 2),
          now: oldTs,
        );
        expect(expiredReq, isNotNull);
        expect(expiredReq!.isExpired, isTrue);
        provider.debugSeedPendingKeySyncRequest(expiredReq);
        expect(provider.pendingKeySyncRequest, isNull);
        final approveExpired = await provider.approvePendingKeySyncRequest(
          authA,
          request: expiredReq,
        );
        expect(approveExpired, isFalse);
        expect(sent.length, equals(1));
      }, () => client);
    });

    test('bundle import skips mismatched priv/pub X25519 entries and ignores unsolicited replyBack bundles', () async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');

      final storageOld = _FakeSecureStorage();
      final storageNew = _FakeSecureStorage();

      await http.runWithClient(() async {
        // Generate an independent bogus keypair for mismatch test.
        final x25519 = X25519();
        final validKp = await x25519.newKeyPair();
        final validPriv = await validKp.extractPrivateKeyBytes();
        final validPub = await validKp.extractPublicKey();
        final wrongPubKp = await x25519.newKeyPair();
        final wrongPub = await wrongPubKp.extractPublicKey();

        // New device creates request & expects bundle.
        E2eeService.instance.debugSetSecureStorage(storageNew);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final req = await E2eeService.instance.buildKeySyncRequest(
          authA,
          deviceId: 'dev-new',
        );

        // Old device approves & constructs bundle, but also verify unsolicited bundle fails on a fresh device.
        E2eeService.instance.debugSetSecureStorage(storageOld);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final approvedReq = await E2eeService.instance.parseKeySyncRequest(
          authA,
          req!,
          myDeviceId: 'dev-old',
        );
        final validBundle =
            await E2eeService.instance.approveAndBuildKeySyncBundle(
          authA,
          request: approvedReq!,
          myDeviceId: 'dev-old',
        );
        expect(validBundle, isNotNull);

        // Unsolicited replyBack bundle sent to old device ('dev-old') by attacker key -> rejected.
        final attackerSig = {
          'type': 'E2EE_KEY_SYNC_BUNDLE',
          'fromUserId': 'user-a',
          'deviceId': 'attacker-dev',
          'targetDeviceId': 'dev-old',
          'senderPublicKey': base64Encode(wrongPub.bytes),
          'iv': validBundle!['iv'],
          'ciphertext': validBundle['ciphertext'],
          'replyBack': true,
        };
        final unsolicitedResult =
            await E2eeService.instance.handleKeySyncSignal(
          authA,
          attackerSig,
          myDeviceId: 'dev-old',
        );
        expect(unsolicitedResult.keysImported, isFalse);
        expect(unsolicitedResult.replyPayload, isNull);

        // Craft a bundle encrypted to dev-new containing 1 mismatched entry and 1 valid entry.
        final aesGcm = AesGcm.with256bits();
        final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
        final oldPrivBytes = base64Decode(
          (jsonDecode(storageOld.values['e2ee_x25519_keyring_user-a']!)
                  as List)
              .first['priv'] as String,
        );
        final oldKp = await x25519.newKeyPairFromSeed(oldPrivBytes);
        final oldPub = await oldKp.extractPublicKey();
        final shared = await x25519.sharedSecretKey(
          keyPair: oldKp,
          remotePublicKey: SimplePublicKey(
            base64Decode(req['publicKey'] as String),
            type: KeyPairType.x25519,
          ),
        );
        final transportKey = await hkdf.deriveKey(
          secretKey: shared,
          nonce: const <int>[],
          info: utf8.encode('love-in-chat-e2ee-v1'),
        );
        final payloadJson = jsonEncode({
          'keys': [
            {
              // Mismatched priv/pub!
              'priv': base64Encode(validPriv),
              'pub': base64Encode(wrongPub.bytes),
              'kv': 9,
            },
            {
              // Valid matching priv/pub!
              'priv': base64Encode(validPriv),
              'pub': base64Encode(validPub.bytes),
              'kv': 2,
            },
          ],
          'siblingPubs': const <String>[],
        });
        final box = await aesGcm.encrypt(
          utf8.encode(payloadJson),
          secretKey: transportKey,
        );

        final craftedBundle = {
          'type': 'E2EE_KEY_SYNC_BUNDLE',
          'fromUserId': 'user-a',
          'deviceId': 'dev-old',
          'targetDeviceId': 'dev-new',
          'senderPublicKey': base64Encode(oldPub.bytes),
          'iv': base64Encode(box.nonce),
          'ciphertext': base64Encode([...box.cipherText, ...box.mac.bytes]),
          'replyBack': false,
        };

        E2eeService.instance.debugSetSecureStorage(storageNew);
        final importRes = await E2eeService.instance.handleKeySyncSignal(
          authA,
          craftedBundle,
          myDeviceId: 'dev-new',
        );
        expect(importRes.keysImported, isTrue);

        final storedKeyring = jsonDecode(
          storageNew.values['e2ee_x25519_keyring_user-a']!,
        ) as List;
        final storedPubs = storedKeyring.map((e) => e['pub'] as String).toList();
        expect(storedPubs, contains(base64Encode(validPub.bytes)));
        expect(storedPubs, isNot(contains(base64Encode(wrongPub.bytes))));
      }, () => client);
    });
  });

  group('UI widgets for F4 Retry banner, F1 error reason, and F3 device fingerprint', () {
    testWidgets('ConversationBody shows Retry storage banner, device verification code, Restore keys button, and sendError text', (tester) async {
      final server = _FakeBackend();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final conv = _privateConv('conv-ui', 'user-a', 'user-b');

      await http.runWithClient(() async {
        // Pre-seed this device (storageA) with its uploaded key, then simulate
        // a second device uploading a newer key to the server before cold-start
        // Android Keystore throws a transient read error on storageA.
        E2eeService.instance.debugSetSecureStorage(storageA);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final ownPub = storageA.values['e2ee_x25519_pub_user-a'];

        final otherStorage = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(otherStorage);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        // Restore storageA's uploaded_pub marker so ensureIdentityKeyUploaded
        // does not overwrite the newer server key after recovery.
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('e2ee_uploaded_pub_user-a', ownPub!);

        E2eeService.instance.debugSetSecureStorage(storageA);
        storageA.throwOnRead = true;

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(conv);

        // Trigger F4 key storage error & F1 failed message reason.
        await provider.sendMessage(authA, conv.id, 'Blocked message');
        provider.debugSeedActiveMessages(conv.id, [
          MessageResponse(
            id: 'fail-ui',
            conversationId: conv.id,
            senderId: 'user-a',
            senderUsername: 'user-a',
            type: MessageType.TEXT,
            content: 'Failed plaintext',
            isRead: false,
            sendStatus: MessageSendStatus.failed,
            sendError: 'Encryption required - message not sent',
          ),
          MessageResponse(
            id: 'locked-incoming',
            conversationId: conv.id,
            senderId: 'user-b',
            senderUsername: 'user-b',
            type: MessageType.TEXT,
            content: 'CIPHER',
            isRead: false,
            isEncrypted: true,
          ),
        ]);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authA),
              ChangeNotifierProvider<ConversationProvider>.value(
                value: provider,
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [ConversationBody()],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.textContaining('Unable to access encryption keys in secure storage'),
          findsOneWidget,
        );
        expect(find.text('Retry'), findsOneWidget);
        expect(
          find.textContaining('Encryption required - message not sent'),
          findsOneWidget,
        );

        // Recover storage and tap Retry.
        storageA.throwOnRead = false;
        // Also ensure authB exists so nothing throws.
        final storageB = _FakeSecureStorage();
        E2eeService.instance.debugSetSecureStorage(storageB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        E2eeService.instance.debugSetSecureStorage(storageA);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(provider.e2eeKeyStorageError, isFalse);
        expect(find.text('Restore keys from another device'), findsOneWidget);
        expect(find.textContaining('Your device code:'), findsOneWidget);
      }, () => client);
    });

    testWidgets('showE2eeKeySyncApprovalDialog shows device info, fingerprint, and gates approval', (tester) async {
      final req = KeySyncApprovalRequest(
        requesterUserId: 'user-a',
        deviceId: 'dev-xyz',
        deviceName: 'Pixel 9',
        publicKey: base64Encode(List<int>.filled(32, 7)),
        keyVersion: 1,
        fingerprint: 'AB12-CD34-EF56-7890',
        receivedAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(minutes: 2)),
      );

      bool? approvedResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  approvedResult =
                      await showE2eeKeySyncApprovalDialog(ctx, req);
                },
                child: const Text('Prompt'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Prompt'));
      await tester.pumpAndSettle();

      expect(find.text('Allow encryption key restore?'), findsOneWidget);
      expect(find.text('Device: Pixel 9'), findsOneWidget);
      expect(find.text('Device ID: dev-xyz'), findsOneWidget);
      expect(find.text('AB12-CD34-EF56-7890'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);

      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(approvedResult, isTrue);
    });
  });
}
