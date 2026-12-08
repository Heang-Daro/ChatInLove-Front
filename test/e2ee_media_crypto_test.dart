import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_pkg;
import 'package:flutter/widgets.dart';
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
import 'package:love_in_chat/service/E2eeService.dart';
import 'package:love_in_chat/service/EncryptedMediaService.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('e2ee_media_test_');
    EncryptedMediaService.instance.clearMemoryCaches();
    EncryptedMediaService.instance.debugBaseCacheDirOverride = tempRoot.path;
    E2eeService.instance.clearMemoryCaches();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    EncryptedMediaService.instance.clearMemoryCaches();
    EncryptedMediaService.instance.debugBaseCacheDirOverride = null;
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  Uint8List pseudoRandomBytes(int length, int seed) {
    final rng = Random(seed);
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  test(
    'Multi-chunk AES-256-GCM file encryption & SHA-256 verified decryption roundtrips large payload cleanly',
    () async {
      // 600 KiB payload across 3 chunks of 256 KiB (262,144 + 262,144 + 89,312).
      final originalBytes = pseudoRandomBytes(600 * 1024, 42);
      final inputFile = File('${tempRoot.path}${Platform.pathSeparator}sample.mp4');
      await inputFile.writeAsBytes(originalBytes);

      final encrypted = await EncryptedMediaService.instance.encryptFileToTempBlob(
        inputFile,
        mimeType: 'video/mp4',
      );

      expect(encrypted.encryptedFile, isNotNull);
      expect(await encrypted.encryptedFile!.exists(), isTrue);
      expect(encrypted.plainSize, equals(originalBytes.length));
      // 3 chunks each add a 16-byte GCM authentication tag.
      expect(encrypted.encryptedSize, equals(originalBytes.length + 3 * 16));
      expect(encrypted.sha256Checksum.length, equals(64));

      final decryptedOut = File(
        '${tempRoot.path}${Platform.pathSeparator}decrypted.mp4',
      );
      final plainLen = await verifyAndDecryptFileChunked(
        encPath: encrypted.encryptedFile!.path,
        outputPath: decryptedOut.path,
        keyBytes: base64Decode(encrypted.aesKeyBase64),
        baseIvBytes: base64Decode(encrypted.ivBase64),
        expectedSha256: encrypted.sha256Checksum,
      );

      expect(plainLen, equals(originalBytes.length));
      expect(await decryptedOut.readAsBytes(), equals(originalBytes));
    },
  );

  test(
    'SHA-256 checksum mismatch aborts before decryption and rejects tampered ciphertext',
    () async {
      final originalBytes = pseudoRandomBytes(300 * 1024, 9);
      final inputFile = File('${tempRoot.path}${Platform.pathSeparator}img.jpg');
      await inputFile.writeAsBytes(originalBytes);

      final encrypted = await EncryptedMediaService.instance.encryptFileToTempBlob(
        inputFile,
        mimeType: 'image/jpeg',
      );

      // Corrupt byte 10 inside encrypted blob while keeping original sha256.
      final tamperedBytes = await encrypted.encryptedFile!.readAsBytes();
      tamperedBytes[10] ^= 0xFF;
      await encrypted.encryptedFile!.writeAsBytes(tamperedBytes);

      final decryptedOut = File(
        '${tempRoot.path}${Platform.pathSeparator}should_not_exist.jpg',
      );

      await expectLater(
        () => verifyAndDecryptFileChunked(
          encPath: encrypted.encryptedFile!.path,
          outputPath: decryptedOut.path,
          keyBytes: base64Decode(encrypted.aesKeyBase64),
          baseIvBytes: base64Decode(encrypted.ivBase64),
          expectedSha256: encrypted.sha256Checksum,
        ),
        throwsA(isA<MediaIntegrityException>()),
      );
      expect(await decryptedOut.exists(), isFalse);
    },
  );

  test(
    'Chunk swap or truncation is rejected by GCM AAD (chunkIndex || isLast) even if SHA-256 matches swapped blob',
    () async {
      final originalBytes = pseudoRandomBytes(10000, 77);
      // Force small 4096-byte chunkSize -> 3 encrypted chunks: [4112, 4112, 1824].
      final encRes = await EncryptedMediaService.instance.encryptBytesChunked(
        originalBytes,
        mimeType: 'video/mp4',
        chunkSize: 4096,
      );
      final blob = Uint8List.fromList(encRes.encryptedBytes!);
      const recSize = 4096 + 16;

      // Swap chunk 0 and chunk 1! Recompute SHA-256 to prove AEAD AAD protects order.
      final swapped = Uint8List.fromList(blob);
      final c0 = blob.sublist(0, recSize);
      final c1 = blob.sublist(recSize, recSize * 2);
      swapped.setRange(0, recSize, c1);
      swapped.setRange(recSize, recSize * 2, c0);
      final swappedSha = crypto_pkg.sha256.convert(swapped).toString();

      final swappedDesc = EncryptedMediaDescriptor(
        mediaUrl: '/files/swapped.bin',
        aesKey: encRes.aesKeyBase64,
        iv: encRes.ivBase64,
        sha256Checksum: swappedSha,
        mimeType: 'video/mp4',
        fileSize: swapped.length,
        plainSize: originalBytes.length,
        chunkSize: 4096,
      );

      await expectLater(
        () => EncryptedMediaService.instance.verifyAndDecryptBytesChunked(
          encryptedBytes: swapped,
          descriptor: swappedDesc,
        ),
        throwsA(isA<MediaIntegrityException>()),
      );

      // Truncate the last chunk while matching truncated SHA-256 -> isLast AAD rejects!
      final truncated = blob.sublist(0, recSize * 2);
      final truncSha = crypto_pkg.sha256.convert(truncated).toString();
      final truncDesc = EncryptedMediaDescriptor(
        mediaUrl: '/files/trunc.bin',
        aesKey: encRes.aesKeyBase64,
        iv: encRes.ivBase64,
        sha256Checksum: truncSha,
        mimeType: 'video/mp4',
        fileSize: truncated.length,
        plainSize: originalBytes.length,
        chunkSize: 4096,
      );

      await expectLater(
        () => EncryptedMediaService.instance.verifyAndDecryptBytesChunked(
          encryptedBytes: truncated,
          descriptor: truncDesc,
        ),
        throwsA(isA<MediaIntegrityException>()),
      );
    },
  );

  test(
    'Sender precache stores decrypted file inside user .nomedia sandbox and does not expose key JSON in displayContent',
    () async {
      final originalBytes = pseudoRandomBytes(32768, 123);
      final plainFile = File('${tempRoot.path}${Platform.pathSeparator}pic.jpg');
      await plainFile.writeAsBytes(originalBytes);

      final enc = await EncryptedMediaService.instance.encryptFileToTempBlob(
        plainFile,
        mimeType: 'image/jpeg',
      );
      final desc = enc.buildDescriptor('/api/media/files/enc_1.bin');

      await EncryptedMediaService.instance.precacheSenderPlainFile(
        userId: 'user-a',
        compressedPlainFile: plainFile,
        descriptor: desc,
      );

      final cached = await EncryptedMediaService.instance.getCachedDecryptedFile(
        userId: 'user-a',
        descriptor: desc,
      );
      expect(cached, isNotNull);
      expect(await cached!.readAsBytes(), equals(originalBytes));

      final nomedia = File(
        '${tempRoot.path}${Platform.pathSeparator}e2ee_media_cache${Platform.pathSeparator}.nomedia',
      );
      expect(await nomedia.exists(), isTrue);

      final msg = MessageResponse(
        id: 'm1',
        conversationId: 'c1',
        senderId: 'user-a',
        senderUsername: 'A',
        type: MessageType.IMAGE,
        content: '{"ciphertext":"opaque"}',
        isRead: false,
        isEncrypted: true,
        decryptedContent: desc.toJsonString(),
      );
      expect(msg.displayContent, isNot(contains(desc.aesKey)));
      expect(msg.previewText, equals('Image'));
      expect(msg.encryptedMediaDescriptor?.sha256Checksum, equals(desc.sha256Checksum));
    },
  );

  test(
    'End-to-end E2eeService encrypts and decrypts IMAGE descriptor between sender and recipient',
    () async {
      final keysByUser = <String, Map<String, dynamic>>{};
      final client = MockClient((req) async {
        if (req.method == 'PUT' && req.url.path == '/api/e2ee/keys/me') {
          final uid = (req.headers['Authorization'] ?? '')
              .replaceFirst('Bearer test-token-', '');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final record = {
            'userId': uid,
            'identityPublicKey': body['identityPublicKey'],
            'keyVersion': 1,
            'algorithm': E2eeService.algorithmName,
          };
          keysByUser[uid] = record;
          return http.Response(jsonEncode(record), 200);
        }
        if (req.method == 'GET' && req.url.path.startsWith('/api/e2ee/keys/')) {
          final uid = req.url.path.substring('/api/e2ee/keys/'.length);
          final rec = keysByUser[uid];
          if (rec == null) return http.Response('Not found', 404);
          return http.Response(jsonEncode(rec), 200);
        }
        return http.Response('Not found', 404);
      });

      final authA = _TestAuthProvider('user-a');
      final authB = _TestAuthProvider('user-b');
      final conv = ConversationResponse(
        id: 'conv-img',
        type: ConversationType.PRIVATE,
        members: [
          ConversationMemberResponse(userId: 'user-a', username: 'A', role: 'MEMBER'),
          ConversationMemberResponse(userId: 'user-b', username: 'B', role: 'MEMBER'),
        ],
      );

      final userASecure = <String, String>{};
      final userBSecure = <String, String>{};

      await http.runWithClient(() async {
        FlutterSecureStorage.setMockInitialValues(userBSecure);
        SharedPreferences.setMockInitialValues({});
        await E2eeService.instance.ensureIdentityKeyUploaded(authB);
        userBSecure.addAll(await const FlutterSecureStorage().readAll());

        E2eeService.instance.clearMemoryCaches();
        FlutterSecureStorage.setMockInitialValues(userASecure);
        SharedPreferences.setMockInitialValues({});
        await E2eeService.instance.ensureIdentityKeyUploaded(authA);

        final mediaPlain = pseudoRandomBytes(65536, 555);
        final encMedia = await EncryptedMediaService.instance
            .encryptBytesChunked(mediaPlain, mimeType: 'image/jpeg');
        final desc = encMedia.buildDescriptor('/api/files/enc_test.bin');

        final e2eeEnvelope = await E2eeService.instance
            .encryptMessageForConversation(
          authA,
          conversation: conv,
          plaintext: desc.toJsonString(),
        );
        expect(e2eeEnvelope, isNotNull);

        final networkMessage = MessageResponse(
          id: 'msg-img-1',
          conversationId: conv.id,
          senderId: 'user-a',
          senderUsername: 'A',
          type: MessageType.IMAGE,
          content: e2eeEnvelope!.content,
          isRead: false,
          isEncrypted: true,
          encryptionAlgorithm: e2eeEnvelope.encryptionAlgorithm,
          senderKeyVersion: e2eeEnvelope.senderKeyVersion,
          encryptionIv: e2eeEnvelope.encryptionIv,
        );

        // Recipient B receives networkMessage, decrypts envelope -> descriptor -> media bytes!
        E2eeService.instance.clearMemoryCaches();
        FlutterSecureStorage.setMockInitialValues(userBSecure);
        SharedPreferences.setMockInitialValues({});
        final decryptedMsg = await E2eeService.instance.decryptMessage(
          authB,
          networkMessage,
          conversation: conv,
        );

        final parsedDesc = decryptedMsg.encryptedMediaDescriptor;
        expect(parsedDesc, isNotNull);
        expect(parsedDesc!.sha256Checksum, equals(encMedia.sha256Checksum));

        final recoveredBytes = await EncryptedMediaService.instance
            .verifyAndDecryptBytesChunked(
          encryptedBytes: encMedia.encryptedBytes!,
          descriptor: parsedDesc,
        );
        expect(recoveredBytes, equals(mediaPlain));
      }, () => client);
    },
  );
}
