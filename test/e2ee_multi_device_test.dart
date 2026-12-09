import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:love_in_chat/model/Response/ConversationMemberResponse.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/screen/message/ImageMessageBubble.dart';
import 'package:love_in_chat/service/E2eeService.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAuthProvider extends ChangeNotifier implements AuthProvider {
  _TestAuthProvider(this._userId);

  final String _userId;

  @override
  String? get currentUserId => _userId;

  @override
  String? get accessToken => 'test-token-$_userId';

  @override
  Future<http.Response> authorizedRequest(
    Future<http.Response> Function(String token) send,
  ) =>
      send('test-token-$_userId');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SimulatedDevice {
  _SimulatedDevice(this.name);

  final String name;
  final Map<String, String> secureStorage = {};
  final Map<String, Object> prefs = {};
}

class _FakeE2eeServer {
  final Map<String, PeerE2eeKey> keysByUser = {};

  http.Client createClient() {
    return MockClient((request) async {
      final path = request.url.path;

      if (request.method == 'PUT' && path == '/api/e2ee/keys/me') {
        final auth = request.headers['Authorization'] ?? '';
        final userId = auth.replaceFirst('Bearer test-token-', '').trim();
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final existing = keysByUser[userId];
        final nextVersion =
            existing == null ? 1 : existing.keyVersion + 1;
        final updated = PeerE2eeKey(
          userId: userId,
          identityPublicKey: body['identityPublicKey'].toString(),
          keyVersion: nextVersion,
          algorithm:
              (body['algorithm'] ?? E2eeService.algorithmName).toString(),
        );
        keysByUser[userId] = updated;
        return http.Response(
          jsonEncode({
            'userId': updated.userId,
            'identityPublicKey': updated.identityPublicKey,
            'keyVersion': updated.keyVersion,
            'algorithm': updated.algorithm,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (request.method == 'GET' && path.startsWith('/api/e2ee/keys/')) {
        final targetUserId = path.substring('/api/e2ee/keys/'.length);
        final key = keysByUser[targetUserId];
        if (key == null) {
          return http.Response('Not found', 404);
        }
        return http.Response(
          jsonEncode({
            'userId': key.userId,
            'identityPublicKey': key.identityPublicKey,
            'keyVersion': key.keyVersion,
            'algorithm': key.algorithm,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (request.method == 'POST' && path == '/api/e2ee/keys/batch') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final userIds =
            (body['userIds'] as List?)?.map((e) => e.toString()).toList() ??
                const <String>[];
        final items = <Map<String, dynamic>>[];
        for (final uid in userIds) {
          final key = keysByUser[uid];
          if (key != null) {
            items.add({
              'userId': key.userId,
              'identityPublicKey': key.identityPublicKey,
              'keyVersion': key.keyVersion,
              'algorithm': key.algorithm,
            });
          }
        }
        return http.Response(
          jsonEncode(items),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      return http.Response('Unhandled route: ${request.method} $path', 404);
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  _SimulatedDevice? activeDevice;

  Future<void> flushActiveDevice() async {
    final current = activeDevice;
    if (current == null) return;
    current.secureStorage
      ..clear()
      ..addAll(await const FlutterSecureStorage().readAll());
    final sp = await SharedPreferences.getInstance();
    current.prefs.clear();
    for (final key in sp.getKeys()) {
      final val = sp.get(key);
      if (val != null) current.prefs[key] = val;
    }
  }

  Future<void> switchDevice(_SimulatedDevice target) async {
    await flushActiveDevice();
    E2eeService.instance.clearMemoryCaches();
    FlutterSecureStorage.setMockInitialValues(
      Map<String, String>.from(target.secureStorage),
    );
    SharedPreferences.setMockInitialValues(
      Map<String, Object>.from(target.prefs),
    );
    activeDevice = target;
  }

  setUp(() {
    activeDevice = null;
    E2eeService.instance.clearMemoryCaches();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    E2eeService.instance.clearMemoryCaches();
  });

  ConversationResponse privateConversation(String userA, String userB) {
    return ConversationResponse(
      id: 'conv-1',
      type: ConversationType.PRIVATE,
      members: [
        ConversationMemberResponse(userId: userA, username: 'User A', role: 'MEMBER'),
        ConversationMemberResponse(userId: userB, username: 'User B', role: 'MEMBER'),
      ],
    );
  }

  test(
    'Old device detects new device server key and wraps new 1-on-1 messages for both new device and peer without STOMP sync',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final conv = privateConversation('user-a', 'user-b');

      await http.runWithClient(() async {
        // 1. Old device A1 and peer B upload their initial identity keys.
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final keyA1 = server.keysByUser['user-a']!.identityPublicKey;

        await switchDevice(devB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);

        // 2. User logs into brand-new device A2 (replaces server key with pub_2).
        await switchDevice(devA2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final keyA2 = server.keysByUser['user-a']!.identityPublicKey;
        expect(keyA2, isNot(equals(keyA1)));

        // 3. Back on old device A1 (no STOMP sync occurred): ensureIdentityKeyUploaded
        //    notices pub_2 as sibling without overwriting it, and encrypts outgoing msg.
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        expect(server.keysByUser['user-a']!.identityPublicKey, equals(keyA2));

        final payload = await E2eeService.instance.encryptMessageForConversation(
          authA,
          conversation: conv,
          plaintext: 'សួស្តីពី device ចាស់',
        );
        expect(payload, isNotNull);

        final sentMsg = MessageResponse(
          id: 'msg-1',
          conversationId: conv.id,
          senderId: 'user-a',
          senderUsername: 'User A',
          type: MessageType.TEXT,
          content: payload!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: payload.encryptionAlgorithm,
          senderKeyVersion: payload.senderKeyVersion,
          encryptionIv: payload.encryptionIv,
        );

        // 4. New device A2 (holding ONLY priv_2) decrypts the new message.
        await switchDevice(devA2);
        final decOnA2 = await E2eeService.instance.decryptMessage(
          authA,
          sentMsg,
          conversation: conv,
        );
        expect(decOnA2.decryptedContent, equals('សួស្តីពី device ចាស់'));

        // 5. Peer B also decrypts the message cleanly.
        await switchDevice(devB);
        final decOnB = await E2eeService.instance.decryptMessage(
          authB,
          sentMsg,
          conversation: conv,
        );
        expect(decOnB.decryptedContent, equals('សួស្តីពី device ចាស់'));
      }, () => client);
    },
  );

  test(
    'STOMP key sync exchanges keyrings between devices and unlocks previously undecryptable messages',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final conv = privateConversation('user-a', 'user-b');

      await http.runWithClient(() async {
        // Peer B encrypts for user-a while pub_1 is active on server.
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        await switchDevice(devB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        final msgFromBToKey1Payload =
            await E2eeService.instance.encryptMessageForConversation(
          authB,
          conversation: conv,
          plaintext: 'សារចូលមកកាន់ key ចាស់',
        );
        expect(msgFromBToKey1Payload, isNotNull);

        final msgForKey1 = MessageResponse(
          id: 'msg-k1',
          conversationId: conv.id,
          senderId: 'user-b',
          senderUsername: 'User B',
          type: MessageType.TEXT,
          content: msgFromBToKey1Payload!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: msgFromBToKey1Payload.encryptionAlgorithm,
          senderKeyVersion: msgFromBToKey1Payload.senderKeyVersion,
          encryptionIv: msgFromBToKey1Payload.encryptionIv,
        );

        // New device A2 logs in (uploads pub_2) -> cannot decrypt msgForKey1 yet.
        await switchDevice(devA2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final beforeSync = await E2eeService.instance.decryptMessage(
          authA,
          msgForKey1,
          conversation: conv,
        );
        expect(beforeSync.decryptedContent, isNull);

        // Run encrypted STOMP key sync protocol between A2 and A1.
        final req = await E2eeService.instance.buildKeySyncRequest(
          authA,
          deviceId: 'dev-2',
        );
        expect(req, isNotNull);

        await switchDevice(devA1);
        final unapproved = await E2eeService.instance.handleKeySyncSignal(
          authA,
          req!,
          myDeviceId: 'dev-1',
        );
        expect(unapproved.replyPayload, isNull);

        final parsedReq = await E2eeService.instance.parseKeySyncRequest(
          authA,
          req,
          myDeviceId: 'dev-1',
        );
        expect(parsedReq, isNotNull);
        final step1Bundle =
            await E2eeService.instance.approveAndBuildKeySyncBundle(
          authA,
          request: parsedReq!,
          myDeviceId: 'dev-1',
        );
        expect(step1Bundle, isNotNull);

        await switchDevice(devA2);
        final step2 = await E2eeService.instance.handleKeySyncSignal(
          authA,
          step1Bundle!,
          myDeviceId: 'dev-2',
        );
        expect(step2.keysImported, isTrue);
        expect(step2.replyPayload, isNotNull);

        await switchDevice(devA1);
        final step3 = await E2eeService.instance.handleKeySyncSignal(
          authA,
          step2.replyPayload!,
          myDeviceId: 'dev-1',
        );
        expect(step3.keysImported, isTrue);
        expect(step3.replyPayload, isNull);

        // New device A2 now unlocks msgForKey1!
        await switchDevice(devA2);
        final afterSyncA2 = await E2eeService.instance.decryptMessage(
          authA,
          msgForKey1,
          conversation: conv,
        );
        expect(afterSyncA2.decryptedContent, equals('សារចូលមកកាន់ key ចាស់'));

        // Peer B refreshes to pub_2 and sends a new message; old device A1 now decrypts it too!
        await switchDevice(devB);
        final freshPayload =
            await E2eeService.instance.encryptDirectMessage(
          authB,
          recipientUserId: 'user-a',
          plaintext: 'សារថ្មីទៅ key ថ្មី',
        );
        // Force B's cache refresh to simulate B sending after A2 uploaded pub_2.
        await E2eeService.instance.getPeerKey(authB, 'user-a', forceRefresh: true);
        final payloadForKey2 =
            await E2eeService.instance.encryptDirectMessage(
          authB,
          recipientUserId: 'user-a',
          plaintext: 'សារថ្មីទៅ key ថ្មី',
        );
        expect(freshPayload, isNotNull);
        expect(payloadForKey2, isNotNull);

        final msgForKey2 = MessageResponse(
          id: 'msg-k2',
          conversationId: conv.id,
          senderId: 'user-b',
          senderUsername: 'User B',
          type: MessageType.TEXT,
          content: payloadForKey2!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: payloadForKey2.encryptionAlgorithm,
          senderKeyVersion: payloadForKey2.senderKeyVersion,
          encryptionIv: payloadForKey2.encryptionIv,
        );

        await switchDevice(devA1);
        final afterSyncA1 = await E2eeService.instance.decryptMessage(
          authA,
          msgForKey2,
          conversation: conv,
        );
        expect(afterSyncA1.decryptedContent, equals('សារថ្មីទៅ key ថ្មី'));
      }, () => client);
    },
  );

  test(
    'Group message wraps AES key for sibling own-devices as well as group members',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final authC = _TestAuthProvider('user-c');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final devC = _SimulatedDevice('C');

      final groupConv = ConversationResponse(
        id: 'group-1',
        type: ConversationType.GROUP,
        members: [
          ConversationMemberResponse(userId: 'user-a', username: 'A', role: 'OWNER'),
          ConversationMemberResponse(userId: 'user-b', username: 'B', role: 'MEMBER'),
          ConversationMemberResponse(userId: 'user-c', username: 'C', role: 'MEMBER'),
        ],
      );

      await http.runWithClient(() async {
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        await switchDevice(devB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        await switchDevice(devC);
        await E2eeService.instance.ensureIdentityKeyUploaded(authC);
        await switchDevice(devA2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final payload = await E2eeService.instance.encryptMessageForConversation(
          authA,
          conversation: groupConv,
          plaintext: 'សួស្តីក្រុម',
        );
        expect(payload, isNotNull);

        final msg = MessageResponse(
          id: 'gmsg-1',
          conversationId: groupConv.id,
          senderId: 'user-a',
          senderUsername: 'A',
          type: MessageType.TEXT,
          content: payload!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: payload.encryptionAlgorithm,
          senderKeyVersion: payload.senderKeyVersion,
          encryptionIv: payload.encryptionIv,
        );

        await switchDevice(devA2);
        expect(
          (await E2eeService.instance.decryptMessage(authA, msg, conversation: groupConv))
              .decryptedContent,
          equals('សួស្តីក្រុម'),
        );

        await switchDevice(devB);
        expect(
          (await E2eeService.instance.decryptMessage(authB, msg, conversation: groupConv))
              .decryptedContent,
          equals('សួស្តីក្រុម'),
        );

        await switchDevice(devC);
        expect(
          (await E2eeService.instance.decryptMessage(authC, msg, conversation: groupConv))
              .decryptedContent,
          equals('សួស្តីក្រុម'),
        );
      }, () => client);
    },
  );

  test(
    'Decrypt failure within cache TTL force-refreshes peer public key and recovers',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devB1 = _SimulatedDevice('B1');
      final devB2 = _SimulatedDevice('B2');
      final conv = privateConversation('user-a', 'user-b');

      await http.runWithClient(() async {
        await switchDevice(devB1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);

        // User A caches User B's old key (B1).
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final cachedB1 = await E2eeService.instance.getPeerKey(authA, 'user-b');
        expect(cachedB1, isNotNull);

        // User B switches to a new device B2 and sends a message encrypted with B2's key.
        await switchDevice(devB2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        final payload = await E2eeService.instance.encryptDirectMessage(
          authB,
          recipientUserId: 'user-a',
          plaintext: 'ផ្ញើពី B2 ក្រោយប្តូរ key',
        );
        expect(payload, isNotNull);

        final msg = MessageResponse(
          id: 'msg-rot',
          conversationId: conv.id,
          senderId: 'user-b',
          senderUsername: 'User B',
          type: MessageType.TEXT,
          content: payload!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: payload.encryptionAlgorithm,
          senderKeyVersion: payload.senderKeyVersion,
          encryptionIv: payload.encryptionIv,
        );

        // User A still has B1 cached (< 2m TTL), so decryptMessage must
        // force-refresh user-b's key on failure and succeed cleanly.
        await switchDevice(devA1);
        final dec = await E2eeService.instance.decryptMessage(
          authA,
          msg,
          conversation: conv,
        );
        expect(dec.decryptedContent, equals('ផ្ញើពី B2 ក្រោយប្តូរ key'));
      }, () => client);
    },
  );

  test(
    'ConversationProvider.retryDecryptPendingMessages unlocks lastMessage after key sync',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final conv = privateConversation('user-a', 'user-b');

      await http.runWithClient(() async {
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        await switchDevice(devB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        final payload = await E2eeService.instance.encryptDirectMessage(
          authB,
          recipientUserId: 'user-a',
          plaintext: 'Locked until key sync',
        );
        expect(payload, isNotNull);

        final lockedLastMessage = MessageResponse(
          id: 'msg-lock',
          conversationId: conv.id,
          senderId: 'user-b',
          senderUsername: 'User B',
          type: MessageType.TEXT,
          content: payload!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: payload.encryptionAlgorithm,
          senderKeyVersion: payload.senderKeyVersion,
          encryptionIv: payload.encryptionIv,
        );

        await switchDevice(devA2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final provider = ConversationProvider();
        provider.syncAuthSession(authA);
        provider.conversations.add(
          ConversationResponse(
            id: conv.id,
            type: ConversationType.PRIVATE,
            members: conv.members,
            lastMessage: lockedLastMessage,
          ),
        );

        int notifyCount = 0;
        provider.addListener(() => notifyCount++);

        // Sync A1's key to A2.
        final req = await E2eeService.instance.buildKeySyncRequest(
          authA,
          deviceId: 'dev-2',
        );
        await switchDevice(devA1);
        final unapproved = await E2eeService.instance.handleKeySyncSignal(
          authA,
          req!,
          myDeviceId: 'dev-1',
        );
        expect(unapproved.replyPayload, isNull);

        final step1 = await E2eeService.instance.handleKeySyncSignal(
          authA,
          req,
          myDeviceId: 'dev-1',
          approveKeySyncRequest: true,
        );
        expect(step1.replyPayload, isNotNull);
        await switchDevice(devA2);
        final imported = await E2eeService.instance.handleKeySyncSignal(
          authA,
          step1.replyPayload!,
          myDeviceId: 'dev-2',
        );
        expect(imported.keysImported, isTrue);

        await provider.retryDecryptPendingMessages(authA);
        expect(notifyCount, greaterThanOrEqualTo(1));
        expect(
          provider.conversations.first.lastMessage?.decryptedContent,
          equals('Locked until key sync'),
        );
      }, () => client);
    },
  );

  test(
    'reclaimActiveKeyOnServer detects missing sibling key and restores active server key for new messages',
    () async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final conv = privateConversation('user-a', 'user-b');

      await http.runWithClient(() async {
        // 1. Primary phone registers v1.
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        // 2. Secondary PWA/browser logs in and registers v2 on server.
        await switchDevice(devA2);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        // 3. Back on primary phone: status reflects missing v2 key.
        await switchDevice(devA1);
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);
        final beforeStatus = await E2eeService.instance.getServerKeySyncStatus(
          authA,
          forceRefresh: true,
        );
        expect(beforeStatus.hasMissingServerKey, isTrue);
        expect(beforeStatus.serverVersion, equals(2));

        // 4. Reclaim server key for A1.
        final reclaimed =
            await E2eeService.instance.reclaimActiveKeyOnServer(authA);
        expect(reclaimed, isTrue);
        final afterStatus = await E2eeService.instance.getServerKeySyncStatus(
          authA,
          forceRefresh: true,
        );
        expect(afterStatus.hasMissingServerKey, isFalse);

        // 5. New incoming message from B now decrypts on A1.
        await switchDevice(devB);
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        E2eeService.instance.clearMemoryCaches();
        final payload = await E2eeService.instance.encryptDirectMessage(
          authB,
          recipientUserId: 'user-a',
          plaintext: '{"v":1,"kind":"e2ee_media"}',
        );
        expect(payload, isNotNull);

        await switchDevice(devA1);
        final decrypted = await E2eeService.instance.decryptMessage(
          authA,
          MessageResponse(
            id: 'msg-after-reclaim',
            conversationId: conv.id,
            senderId: 'user-b',
            senderUsername: 'User B',
            type: MessageType.IMAGE,
            content: payload!.content,
            isRead: false,
            isEncrypted: true,
            encryptionAlgorithm: payload.encryptionAlgorithm,
            senderKeyVersion: payload.senderKeyVersion,
            encryptionIv: payload.encryptionIv,
          ),
          conversation: conv,
        );
        expect(
          decrypted.decryptedContent,
          equals('{"v":1,"kind":"e2ee_media"}'),
        );
      }, () => client);
    },
  );

  testWidgets(
    'ImageMessageBubble switches from Decrypting to retry prompt when decryption fails',
    (WidgetTester tester) async {
      final server = _FakeE2eeServer();
      final client = server.createClient();
      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final devA1 = _SimulatedDevice('A1');
      final devA2 = _SimulatedDevice('A2');
      final devB = _SimulatedDevice('B');
      final conv = privateConversation('user-a', 'user-b');

      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await switchDevice(devA1);
          await E2eeService.instance.ensureIdentityKeyUploaded(authA);

          await switchDevice(devA2);
          await E2eeService.instance.ensureIdentityKeyUploaded(authA);

          await switchDevice(devB);
          await E2eeService.instance.ensureIdentityKeyUploaded(authB);
          final payload = await E2eeService.instance.encryptDirectMessage(
            authB,
            recipientUserId: 'user-a',
            plaintext: '{"v":1,"kind":"e2ee_media","mediaUrl":"/x.bin"}',
          );

          await switchDevice(devA1);
          final provider = ConversationProvider();
          provider.syncAuthSession(authA);
          provider.conversations.add(conv);

          final lockedImageMsg = MessageResponse(
            id: 'locked-img-1',
            conversationId: conv.id,
            senderId: 'user-b',
            senderUsername: 'User B',
            type: MessageType.IMAGE,
            content: payload!.content,
            isRead: false,
            isEncrypted: true,
            encryptionAlgorithm: payload.encryptionAlgorithm,
            senderKeyVersion: payload.senderKeyVersion,
            encryptionIv: payload.encryptionIv,
          );
          provider.debugSeedActiveMessages(conv.id, [lockedImageMsg]);

          // Verify merge keeps in-memory decryptedContent when content matches.
          final preMerged = provider.debugMergeMessages(
            [lockedImageMsg.copyWith(decryptedContent: 'cached-plain')],
            [lockedImageMsg],
          );
          expect(preMerged.single.decryptedContent, equals('cached-plain'));

          await provider.retryDecryptPendingMessages(authA);
          expect(provider.isMessageDecryptionFailed('locked-img-1'), isTrue);
          expect(provider.hasMissingServerE2eeKey, isTrue);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: authA),
                ChangeNotifierProvider<ConversationProvider>.value(
                  value: provider,
                ),
              ],
              child: MaterialApp(
                home: Scaffold(
                  body: ImageMessageBubble(
                    message: lockedImageMsg,
                    isMe: false,
                  ),
                ),
              ),
            ),
          );

          expect(find.text('Decrypting photo…'), findsNothing);
          expect(find.text('Encrypted on another device'), findsOneWidget);
          expect(find.text('Tap to sync & retry'), findsOneWidget);
        }, () => client);
      });
    },
  );
}
