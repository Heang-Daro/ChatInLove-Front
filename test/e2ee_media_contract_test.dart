import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/service/EncryptedMediaService.dart';
import 'package:love_in_chat/service/ResumableDownloader.dart';
import 'package:love_in_chat/service/ResumableUploadManager.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _AdapterHandler =
    Future<ResponseBody> Function(
      RequestOptions options,
      Uint8List bodyBytes,
    );

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this._handler);

  final _AdapterHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final builder = BytesBuilder(copy: false);
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        builder.add(chunk);
      }
    }
    return _handler(options, builder.takeBytes());
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  int status,
  Map<String, dynamic> body, {
  Map<String, List<String>> headers = const {},
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      'content-type': ['application/json'],
      ...headers,
    },
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('E2EE Media Backend Contract (commit 1b30f74)', () {
    test('ResumableUploadManager encrypt contract, chunkSize, and 422 CHECKSUM_MISMATCH restart', () async {
      final plaintext = Uint8List.fromList(utf8.encode('compressed-video-bytes'));
      final encrypted = await EncryptedMediaService.instance
          .encryptBytesChunked(plaintext, mimeType: 'video/mp4');
      final encBytes = encrypted.encryptedBytes!;

      final initBodies = <Map<String, dynamic>>[];
      final patchOffsets = <String>[];
      var sessionCount = 0;

      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options, body) async {
        final path = options.uri.path;
        if (options.method == 'POST' && path == '/api/media/uploads') {
          expect(options.headers['Authorization'], equals('Bearer jwt-1'));
          final map = Map<String, dynamic>.from(options.data as Map);
          initBodies.add(map);
          sessionCount++;
          return _jsonResponse(201, {
            'uploadId': 'up_$sessionCount',
            'chunkSize': 16,
            'uploadOffset': 0,
          });
        }

        if (options.method == 'PATCH' && path.startsWith('/api/media/uploads/')) {
          final id = path.split('/').last;
          final offset = int.parse(
            options.headers['Upload-Offset'].toString(),
          );
          patchOffsets.add('$id:$offset');
          expect(
            options.headers['Content-Type'],
            equals('application/octet-stream'),
          );

          // Simulate SHA-256 mismatch on first session's final chunk.
          if (id == 'up_1' && offset + body.length >= encBytes.length) {
            return _jsonResponse(422, {'error': 'CHECKSUM_MISMATCH'});
          }

          final nextOffset = offset + body.length;
          if (nextOffset < encBytes.length) {
            return ResponseBody.fromString(
              '',
              204,
              headers: {
                'upload-offset': ['$nextOffset'],
              },
            );
          }

          return _jsonResponse(200, {
            'uploadId': id,
            'uploadedBytes': nextOffset,
            'totalBytes': encBytes.length,
            'completed': true,
            'fileUrl': '/api/media/files/opaque_vid_999',
            'hlsUrl': null,
            'isEncrypted': true,
          });
        }

        return ResponseBody.fromString('', 404);
      });

      final uploader = ResumableUploadManager.forTest(dio);
      final fileUrl = await uploader.uploadBytes(
        bytes: encBytes,
        conversationId: 'conv_abc',
        messageType: MessageType.VIDEO,
        accessToken: 'jwt-1',
        displayLabel: 'secret_vacation.mp4',
        precomputedSha256: encrypted.sha256Checksum,
        isEncrypted: true,
      );

      expect(fileUrl, equals('/api/media/files/opaque_vid_999'));
      expect(
        ResumableUploadManager.extractMediaObjectId(fileUrl),
        equals('opaque_vid_999'),
      );

      // Must have restarted cleanly once after 422 CHECKSUM_MISMATCH.
      expect(sessionCount, equals(2));
      expect(initBodies, hasLength(2));
      for (final body in initBodies) {
        expect(body['totalSize'], equals(encBytes.length));
        expect(body['fileHash'], equals(encrypted.sha256Checksum));
        expect(body['fileHash'].toString().length, equals(64));
        expect(body['isEncrypted'], isTrue);
        expect(body['conversationId'], equals('conv_abc'));
        // Never send original filename / mimeType / keys when encrypted.
        expect(body.containsKey('fileName'), isFalse);
        expect(body.containsKey('mimeType'), isFalse);
        expect(body.containsKey('aesKey'), isFalse);
        expect(body.containsKey('iv'), isFalse);
      }

      // First session aborted immediately after 422 rather than retrying PATCH 5x.
      final up1FinalPatches = patchOffsets
          .where((e) => e.startsWith('up_1:'))
          .toList();
      final up2Patches = patchOffsets
          .where((e) => e.startsWith('up_2:'))
          .toList();
      expect(up1FinalPatches, isNotEmpty);
      expect(up2Patches.first, equals('up_2:0'));
    });

    test('Legacy unencrypted upload still sends fileName and mimeType', () async {
      Map<String, dynamic>? capturedInit;
      final sample = Uint8List.fromList([1, 2, 3, 4, 5]);
      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options, body) async {
        if (options.method == 'POST' && options.uri.path == '/api/media/uploads') {
          capturedInit = Map<String, dynamic>.from(options.data as Map);
          return _jsonResponse(201, {
            'uploadId': 'up_legacy',
            'chunkSize': 2097152,
            'uploadOffset': 0,
          });
        }
        if (options.method == 'PATCH') {
          return _jsonResponse(200, {
            'uploadId': 'up_legacy',
            'uploadedBytes': sample.length,
            'totalBytes': sample.length,
            'completed': true,
            'fileUrl': '/api/media/files/legacy_1',
            'isEncrypted': false,
          });
        }
        return ResponseBody.fromString('', 404);
      });

      final uploader = ResumableUploadManager.forTest(dio);
      final url = await uploader.uploadBytes(
        bytes: sample,
        conversationId: 'conv_bot',
        messageType: MessageType.IMAGE,
        accessToken: 'jwt-1',
        displayLabel: 'photo.jpg',
        isEncrypted: false,
      );

      expect(url, equals('/api/media/files/legacy_1'));
      expect(capturedInit?['isEncrypted'], isFalse);
      expect(capturedInit?['fileName'], equals('photo.jpg'));
      expect(capturedInit?['mimeType'], equals('image/jpeg'));
      expect(capturedInit?['conversationId'], equals('conv_bot'));
    });

    test('ResumableDownloader sends JWT on HEAD and GET, handles 206 resume and 401 refresh', () async {
      final tmpDir = await Directory.systemTemp.createTemp('res_dl_test_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final fullData = Uint8List.fromList(List.generate(20, (i) => i + 10));
      final targetFile = File('${tmpDir.path}/blob.enc');
      final partFile = File('${targetFile.path}.part');
      await partFile.writeAsBytes(fullData.sublist(0, 8));

      final methodsSeen = <String>[];
      final authSeen = <String>[];
      var refreshedCount = 0;

      final dio = Dio();
      dio.httpClientAdapter = _FakeHttpClientAdapter((options, _) async {
        methodsSeen.add(options.method);
        authSeen.add('${options.method}:${options.headers['Authorization']}');

        if (options.headers['Authorization'] != 'Bearer fresh-jwt') {
          return ResponseBody.fromString('Unauthorized', 401);
        }

        if (options.method == 'HEAD') {
          return ResponseBody.fromString(
            '',
            200,
            headers: {
              'accept-ranges': ['bytes'],
              'content-length': ['${fullData.length}'],
            },
          );
        }

        if (options.method == 'GET') {
          expect(options.headers['Range'], equals('bytes=8-'));
          final remaining = fullData.sublist(8);
          return ResponseBody.fromBytes(
            remaining,
            206,
            headers: {
              'content-type': ['application/octet-stream'],
              'content-length': ['${remaining.length}'],
              'content-range': ['bytes 8-${fullData.length - 1}/${fullData.length}'],
            },
          );
        }

        return ResponseBody.fromString('', 404);
      });

      final downloader = ResumableDownloader.forTest(dio);
      final downloaded = await downloader.download(
        fileUrl: 'https://chat.example.com/api/media/files/opaque_abc',
        fileName: 'blob.enc',
        targetFileOverride: targetFile,
        accessToken: 'expired-jwt',
        onRefreshToken: () async {
          refreshedCount++;
          return 'fresh-jwt';
        },
      );

      expect(downloaded, isNotNull);
      expect(await downloaded!.readAsBytes(), equals(fullData));
      expect(refreshedCount, equals(1));
      expect(methodsSeen, containsAll(['HEAD', 'GET']));
      expect(authSeen, contains('HEAD:Bearer expired-jwt'));
      expect(authSeen, contains('HEAD:Bearer fresh-jwt'));
      expect(authSeen, contains('GET:Bearer fresh-jwt'));
    });

    test('MessageMetadata serializes mediaObjectId and SHA-256 verification rejects tampered ciphertext', () async {
      final msg = MessageResponse.fromJson({
        'id': 'm1',
        'conversationId': 'conv_1',
        'senderId': 'u1',
        'senderUsername': 'Alice',
        'type': 'VIDEO',
        'content': 'ciphertext-envelope',
        'isRead': false,
        'isEncrypted': true,
        'encryptionAlgorithm': 'X25519+AES-256-GCM',
        'senderKeyVersion': 2,
        'encryptionIv': 'iv123',
        'sequenceId': 42,
        'metadata': {'mediaObjectId': 'opaque_xyz'},
      });

      expect(msg.metadata?.mediaObjectId, equals('opaque_xyz'));
      expect(msg.sequenceId, equals(42));
      expect(msg.encryptionAlgorithm, equals('X25519+AES-256-GCM'));
      expect(msg.senderKeyVersion, equals(2));
      expect(msg.encryptionIv, equals('iv123'));
      expect(msg.toJson()['metadata'], equals({'mediaObjectId': 'opaque_xyz'}));

      final plain = Uint8List.fromList(utf8.encode('hello-secret-photo'));
      final blob = await EncryptedMediaService.instance.encryptBytesChunked(
        plain,
        mimeType: 'image/jpeg',
      );
      final desc = blob.buildDescriptor('/api/media/files/opaque_xyz');
      expect(
        sha256.convert(blob.encryptedBytes!).toString(),
        equals(desc.sha256Checksum),
      );

      final tampered = Uint8List.fromList(blob.encryptedBytes!);
      tampered[0] ^= 0xFF;
      await expectLater(
        () => EncryptedMediaService.instance.verifyAndDecryptBytesChunked(
          encryptedBytes: tampered,
          descriptor: desc,
        ),
        throwsA(isA<MediaIntegrityException>()),
      );
    });
  });
}
