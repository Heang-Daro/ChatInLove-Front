import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';

/// Progress information for an active or queued upload.
class UploadProgressInfo {
  final String uploadId;
  final String fileName;
  final double progress; // 0.0 to 1.0
  final bool isCompleted;
  final bool isFailed;
  final String? errorMessage;
  final String? remoteUrl;

  const UploadProgressInfo({
    required this.uploadId,
    required this.fileName,
    required this.progress,
    this.isCompleted = false,
    this.isFailed = false,
    this.errorMessage,
    this.remoteUrl,
  });
}

class _UploadSessionInit {
  final String uploadId;
  final int chunkSize;
  final int uploadOffset;

  const _UploadSessionInit({
    required this.uploadId,
    required this.chunkSize,
    required this.uploadOffset,
  });
}

class _RestartUploadSessionException implements Exception {
  final String reason;
  const _RestartUploadSessionException(this.reason);
}

/// Fault-tolerant resumable chunked upload manager aligned with the backend
/// `/api/media/uploads` E2EE & legacy contract:
/// 1. Sends `conversationId`, `totalSize`, ciphertext lowercase `fileHash`, and
///    omits plaintext `fileName` / `mimeType` when `isEncrypted = true`.
/// 2. Honors server-returned `chunkSize` and `uploadOffset`, and queries
///    `HEAD /api/media/uploads/{uploadId}` on resume.
/// 3. Handles HTTP `422 CHECKSUM_MISMATCH` / `400` by clearing stale state and
///    restarting cleanly from `POST /api/media/uploads`.
class ResumableUploadManager {
  static final ResumableUploadManager _instance =
      ResumableUploadManager._internal();
  factory ResumableUploadManager() => _instance;

  ResumableUploadManager._internal()
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 25),
            sendTimeout: const Duration(seconds: 60),
            receiveTimeout: const Duration(seconds: 30),
          ),
        );

  @visibleForTesting
  ResumableUploadManager.forTest(Dio dio) : _dio = dio;

  static const int chunkSize = 2 * 1024 * 1024; // 2MB default chunk
  static const int _maxSessionRestarts = 2;
  static const String _storagePrefix = 'resumable_upload_task_';

  final Dio _dio;

  final Map<String, StreamController<UploadProgressInfo>> _progressControllers =
      {};

  Stream<UploadProgressInfo> watchUpload(String uploadId) {
    _progressControllers.putIfAbsent(
      uploadId,
      () => StreamController<UploadProgressInfo>.broadcast(),
    );
    return _progressControllers[uploadId]!.stream;
  }

  void _emitProgress(UploadProgressInfo info) {
    final controller = _progressControllers[info.uploadId];
    if (controller != null && !controller.isClosed) {
      controller.add(info);
    }
  }

  /// Extracts `<opaqueId>` from `/api/media/files/<opaqueId>` URLs so
  /// encrypted messages can bind authorization via `metadata.mediaObjectId`.
  static String? extractMediaObjectId(String? fileUrl) {
    if (fileUrl == null || fileUrl.trim().isEmpty) return null;
    final parsed = Uri.tryParse(fileUrl.trim());
    final segments = (parsed?.pathSegments ?? const <String>[])
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.length >= 4 &&
        segments[segments.length - 4] == 'api' &&
        segments[segments.length - 3] == 'media' &&
        segments[segments.length - 2] == 'files') {
      return segments.last;
    }
    if (segments.length >= 3 &&
        segments[segments.length - 3] == 'api' &&
        segments[segments.length - 2] == 'files') {
      return segments.last;
    }
    return null;
  }

  /// Streaming lowercase hex SHA-256 calculation.
  Future<String> computeSha256(File file) async {
    final stream = file.openRead();
    final digest = await sha256.bind(stream).first;
    return digest.toString().toLowerCase();
  }

  /// Starts or resumes a file upload (mobile/desktop).
  Future<String?> uploadFile({
    required File file,
    required String conversationId,
    required MessageType messageType,
    required String accessToken,
    String? customMimeType,
    String? overrideFileName,
    String? precomputedSha256,
    bool isEncrypted = false,
    Future<String?> Function()? onRefreshToken,
    Function(double progress)? onProgress,
  }) async {
    final totalSize = await file.length();
    final fileName = overrideFileName ?? file.uri.pathSegments.last;
    final storageKey =
        '$_storagePrefix${file.path.hashCode}_${isEncrypted ? 1 : 0}';

    final raf = await file.open(mode: FileMode.read);
    try {
      return await _executeResumableUpload(
        totalSize: totalSize,
        displayLabel: fileName,
        storageKey: storageKey,
        conversationId: conversationId,
        messageType: messageType,
        initialToken: accessToken,
        customMimeType: customMimeType,
        computeDigest: () async =>
            (precomputedSha256 ?? await computeSha256(file)).toLowerCase(),
        readSlice: (offset, length) async {
          await raf.setPosition(offset);
          return Uint8List.fromList(await raf.read(length));
        },
        isEncrypted: isEncrypted,
        onRefreshToken: onRefreshToken,
        onProgress: onProgress,
      );
    } finally {
      await raf.close();
    }
  }

  /// Starts or resumes a byte-buffer upload (Flutter Web / in-memory blobs).
  Future<String?> uploadBytes({
    required Uint8List bytes,
    required String conversationId,
    required MessageType messageType,
    required String accessToken,
    String displayLabel = 'blob.bin',
    String? customMimeType,
    String? precomputedSha256,
    bool isEncrypted = false,
    Future<String?> Function()? onRefreshToken,
    Function(double progress)? onProgress,
  }) async {
    final digest =
        (precomputedSha256 ?? sha256.convert(bytes).toString()).toLowerCase();
    final storageKey =
        '${_storagePrefix}bytes_${digest.hashCode}_${isEncrypted ? 1 : 0}';

    return _executeResumableUpload(
      totalSize: bytes.length,
      displayLabel: displayLabel,
      storageKey: storageKey,
      conversationId: conversationId,
      messageType: messageType,
      initialToken: accessToken,
      customMimeType: customMimeType,
      computeDigest: () async => digest,
      readSlice: (offset, length) async =>
          Uint8List.sublistView(bytes, offset, offset + length),
      isEncrypted: isEncrypted,
      onRefreshToken: onRefreshToken,
      onProgress: onProgress,
    );
  }

  Future<String?> _executeResumableUpload({
    required int totalSize,
    required String displayLabel,
    required String storageKey,
    required String conversationId,
    required MessageType messageType,
    required String initialToken,
    String? customMimeType,
    required Future<String> Function() computeDigest,
    required Future<Uint8List> Function(int offset, int length) readSlice,
    required bool isEncrypted,
    Future<String?> Function()? onRefreshToken,
    Function(double progress)? onProgress,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    var token = initialToken;
    var allowResumeLookup = true;

    for (var restart = 0; restart <= _maxSessionRestarts; restart++) {
      String? uploadId;
      int currentOffset = 0;
      int activeChunkSize = chunkSize;

      if (allowResumeLookup) {
        final savedJson = prefs.getString(storageKey);
        if (savedJson != null) {
          try {
            final data = json.decode(savedJson);
            if (data is Map<String, dynamic>) {
              final candidateId = data['uploadId']?.toString();
              final savedChunkSize = (data['chunkSize'] as num?)?.toInt();
              if (candidateId != null && candidateId.isNotEmpty) {
                final remoteOffset = await checkRemoteOffset(
                  candidateId,
                  token,
                  onRefreshToken: onRefreshToken,
                  onTokenUpdated: (next) => token = next,
                );
                if (remoteOffset >= 0) {
                  uploadId = candidateId;
                  currentOffset = remoteOffset;
                  if (savedChunkSize != null && savedChunkSize > 0) {
                    activeChunkSize = savedChunkSize;
                  }
                  debugPrint(
                    '[ResumableUpload] Resuming upload $uploadId from offset $currentOffset',
                  );
                } else {
                  await prefs.remove(storageKey);
                }
              }
            }
          } catch (e) {
            debugPrint('[ResumableUpload] Failed to recover previous task: $e');
          }
        }
      }

      if (uploadId == null) {
        final sha256Hash = (await computeDigest()).toLowerCase();
        final initResult = await _initSession(
          fileName: displayLabel,
          mimeType:
              customMimeType ?? _detectMimeType(displayLabel, messageType),
          totalSize: totalSize,
          fileHash: sha256Hash,
          conversationId: conversationId,
          isEncrypted: isEncrypted,
          accessToken: token,
          onRefreshToken: onRefreshToken,
          onTokenUpdated: (next) => token = next,
        );
        if (initResult == null) {
          _emitProgress(
            UploadProgressInfo(
              uploadId: 'failed',
              fileName: displayLabel,
              progress: 0.0,
              isFailed: true,
              errorMessage: 'Could not initialize upload session on server',
            ),
          );
          return null;
        }
        uploadId = initResult.uploadId;
        activeChunkSize = initResult.chunkSize;
        currentOffset = initResult.uploadOffset;

        await prefs.setString(
          storageKey,
          json.encode({
            'uploadId': uploadId,
            'conversationId': conversationId,
            'totalSize': totalSize,
            'chunkSize': activeChunkSize,
            'isEncrypted': isEncrypted,
          }),
        );
      }

      _progressControllers.putIfAbsent(
        uploadId,
        () => StreamController<UploadProgressInfo>.broadcast(),
      );

      try {
        final remoteUrl = await _chunkUploadLoop(
          readSlice: readSlice,
          displayLabel: displayLabel,
          uploadId: uploadId,
          totalSize: totalSize,
          chunkSize: activeChunkSize,
          startOffset: currentOffset,
          accessToken: token,
          onRefreshToken: onRefreshToken,
          onTokenUpdated: (next) => token = next,
          onProgress: onProgress,
        );

        if (remoteUrl != null) {
          await prefs.remove(storageKey);
          _emitProgress(
            UploadProgressInfo(
              uploadId: uploadId,
              fileName: displayLabel,
              progress: 1.0,
              isCompleted: true,
              remoteUrl: remoteUrl,
            ),
          );
          return remoteUrl;
        }

        _emitProgress(
          UploadProgressInfo(
            uploadId: uploadId,
            fileName: displayLabel,
            progress: totalSize > 0
                ? (currentOffset / totalSize).clamp(0.0, 1.0)
                : 0.0,
            isFailed: true,
            errorMessage: 'Upload interrupted. Will resume automatically.',
          ),
        );
        return null;
      } on _RestartUploadSessionException catch (e) {
        debugPrint(
          '[ResumableUpload] Restarting upload session (${e.reason}), attempt ${restart + 1}',
        );
        await prefs.remove(storageKey);
        allowResumeLookup = false;
      }
    }

    return null;
  }

  Future<_UploadSessionInit?> _initSession({
    required String fileName,
    required String mimeType,
    required int totalSize,
    required String fileHash,
    required String conversationId,
    bool isEncrypted = false,
    required String accessToken,
    Future<String?> Function()? onRefreshToken,
    void Function(String nextToken)? onTokenUpdated,
  }) async {
    var token = accessToken;
    for (var authAttempt = 0; authAttempt < 2; authAttempt++) {
      try {
        final body = <String, dynamic>{
          'totalSize': totalSize,
          'fileHash': fileHash.toLowerCase(),
          'isEncrypted': isEncrypted,
          if (conversationId.isNotEmpty) 'conversationId': conversationId,
          if (!isEncrypted) 'fileName': fileName,
          if (!isEncrypted) 'mimeType': mimeType,
        };
        final response = await _dio.post(
          '$REST_URL/api/media/uploads',
          options: Options(
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          ),
          data: body,
        );
        if ((response.statusCode == 201 || response.statusCode == 200) &&
            response.data is Map) {
          final data = Map<String, dynamic>.from(response.data as Map);
          final id = data['uploadId']?.toString();
          if (id == null || id.isEmpty) return null;
          final serverChunk = (data['chunkSize'] as num?)?.toInt();
          final serverOffset = (data['uploadOffset'] as num?)?.toInt() ?? 0;
          return _UploadSessionInit(
            uploadId: id,
            chunkSize: (serverChunk != null && serverChunk > 0)
                ? serverChunk
                : chunkSize,
            uploadOffset: serverOffset >= 0 ? serverOffset : 0,
          );
        }
        return null;
      } catch (e) {
        if (e is DioException &&
            e.response?.statusCode == 401 &&
            authAttempt == 0 &&
            onRefreshToken != null) {
          final refreshed = await onRefreshToken();
          if (refreshed != null && refreshed.isNotEmpty) {
            token = refreshed;
            onTokenUpdated?.call(refreshed);
            continue;
          }
        }
        debugPrint('[ResumableUpload] Init session error: $e');
        return null;
      }
    }
    return null;
  }

  Future<int> checkRemoteOffset(
    String uploadId,
    String accessToken, {
    Future<String?> Function()? onRefreshToken,
    void Function(String nextToken)? onTokenUpdated,
  }) async {
    var token = accessToken;
    for (var authAttempt = 0; authAttempt < 2; authAttempt++) {
      try {
        final response = await _dio.head(
          '$REST_URL/api/media/uploads/$uploadId',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
        final offsetHeader = response.headers.value('Upload-Offset');
        if (offsetHeader != null) {
          return int.parse(offsetHeader);
        }
        return -1;
      } catch (e) {
        if (e is DioException &&
            e.response?.statusCode == 401 &&
            authAttempt == 0 &&
            onRefreshToken != null) {
          final refreshed = await onRefreshToken();
          if (refreshed != null && refreshed.isNotEmpty) {
            token = refreshed;
            onTokenUpdated?.call(refreshed);
            continue;
          }
        }
        debugPrint('[ResumableUpload] Check offset error: $e');
        return -1;
      }
    }
    return -1;
  }

  Future<String?> _chunkUploadLoop({
    required Future<Uint8List> Function(int offset, int length) readSlice,
    required String displayLabel,
    required String uploadId,
    required int totalSize,
    required int chunkSize,
    required int startOffset,
    required String accessToken,
    Future<String?> Function()? onRefreshToken,
    void Function(String nextToken)? onTokenUpdated,
    Function(double progress)? onProgress,
  }) async {
    var token = accessToken;
    int currentOffset = startOffset;

    while (currentOffset < totalSize) {
      final remaining = totalSize - currentOffset;
      final bytesToRead = min(chunkSize, remaining);
      final chunkData = await readSlice(currentOffset, bytesToRead);

      bool chunkUploaded = false;
      int attempts = 0;
      const maxAttempts = 5;
      bool refreshedTokenThisChunk = false;

      while (!chunkUploaded && attempts < maxAttempts) {
        try {
          final response = await _dio.patch(
            '$REST_URL/api/media/uploads/$uploadId',
            data: kIsWeb ? chunkData : Stream.fromIterable([chunkData]),
            options: Options(
              headers: {
                'Authorization': 'Bearer $token',
                'Upload-Offset': currentOffset.toString(),
                'Content-Type': 'application/octet-stream',
                if (!kIsWeb) 'Content-Length': chunkData.length.toString(),
              },
            ),
          );

          if (response.statusCode == 200 || response.statusCode == 204) {
            final serverOffsetHeader = response.headers.value('Upload-Offset');
            final serverOffset = serverOffsetHeader != null
                ? int.tryParse(serverOffsetHeader)
                : null;
            currentOffset = (serverOffset != null && serverOffset > currentOffset)
                ? serverOffset
                : currentOffset + chunkData.length;

            final p = (currentOffset / totalSize).clamp(0.0, 1.0);
            onProgress?.call(p);
            _emitProgress(
              UploadProgressInfo(
                uploadId: uploadId,
                fileName: displayLabel,
                progress: p,
              ),
            );

            chunkUploaded = true;

            if (response.statusCode == 200 && response.data is Map) {
              final data = Map<String, dynamic>.from(response.data as Map);
              return (data['fileUrl'] ?? data['url'])?.toString();
            }
          }
        } catch (e) {
          if (e is DioException) {
            final status = e.response?.statusCode;
            if (status == 401 && !refreshedTokenThisChunk && onRefreshToken != null) {
              refreshedTokenThisChunk = true;
              final refreshed = await onRefreshToken();
              if (refreshed != null && refreshed.isNotEmpty) {
                token = refreshed;
                onTokenUpdated?.call(refreshed);
                continue;
              }
            }
            if (status == 422 || status == 400) {
              throw _RestartUploadSessionException('HTTP $status');
            }
            if (status == 401 || status == 403 || status == 429) {
              debugPrint('[ResumableUpload] Aborting due to HTTP $status');
              return null;
            }
          }
          attempts++;
          debugPrint(
            '[ResumableUpload] Chunk at $currentOffset failed (attempt $attempts): $e',
          );
          await Future.delayed(
            Duration(milliseconds: 400 * pow(2, attempts).toInt()),
          );

          final syncedOffset = await checkRemoteOffset(
            uploadId,
            token,
            onRefreshToken: onRefreshToken,
            onTokenUpdated: (next) => token = next,
          );
          if (syncedOffset >= 0) {
            currentOffset = syncedOffset;
          }
        }
      }

      if (!chunkUploaded) {
        debugPrint(
          '[ResumableUpload] Failed chunk at offset $currentOffset after $maxAttempts attempts.',
        );
        return null;
      }
    }
    return null;
  }

  String _detectMimeType(String fileName, MessageType type) {
    final lower = fileName.toLowerCase();
    if (type == MessageType.VIDEO ||
        lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv')) {
      return 'video/mp4';
    }
    if (type == MessageType.VOICE ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.wav')) {
      return 'audio/m4a';
    }
    if (type == MessageType.IMAGE ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'application/octet-stream';
  }
}
