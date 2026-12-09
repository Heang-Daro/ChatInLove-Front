import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:love_in_chat/api/api.dart';

/// Fault-tolerant resumable file downloader.
///
/// Features:
/// 1. Sends `Authorization: Bearer <jwt>` on `HEAD` and `GET /api/media/files/{opaqueId}`
///    (and refreshes expired tokens on `401` via [onRefreshToken]).
/// 2. Verifies range support & partial length via `HEAD` before resuming `.part`.
/// 3. Properly distinguishes `206 Partial Content` (append) vs `200 OK` (truncate/write)
///    and recovers from `416 Range Not Satisfiable`.
class ResumableDownloader {
  static final ResumableDownloader _instance = ResumableDownloader._internal();
  factory ResumableDownloader() => _instance;

  ResumableDownloader._internal()
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 60),
          ),
        );

  @visibleForTesting
  ResumableDownloader.forTest(Dio dio) : _dio = dio;

  final Dio _dio;

  /// Returns true when [resolvedUrl] targets our backend (e.g. protected
  /// `/api/media/files/{opaqueId}` endpoints that require Bearer JWT).
  static bool requiresBackendAuth(String resolvedUrl) {
    final trimmed = resolvedUrl.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    final path = uri.path;
    if (path.startsWith('/api/media/files/') ||
        path.startsWith('/api/files/') ||
        path.startsWith('/files/')) {
      final apiUri = Uri.tryParse(REST_URL);
      if (!uri.hasScheme || apiUri == null || !apiUri.hasScheme) return true;
      return uri.host == apiUri.host && uri.port == apiUri.port;
    }
    final apiUri = Uri.tryParse(REST_URL);
    if (apiUri != null &&
        uri.hasScheme &&
        uri.host == apiUri.host &&
        uri.port == apiUri.port &&
        uri.scheme == apiUri.scheme) {
      return true;
    }
    return false;
  }

  /// Downloads small/in-memory payloads (such as Web voice notes or attachments)
  /// while attaching `Authorization: Bearer <jwt>` and retrying once on `401`.
  Future<Uint8List?> downloadBytes({
    required String fileUrl,
    String? accessToken,
    Future<String?> Function()? onRefreshToken,
  }) async {
    var token = accessToken;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final resp = await _dio.get<List<int>>(
          fileUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          ),
        );
        final data = resp.data;
        if (data != null && data.isNotEmpty) {
          return Uint8List.fromList(data);
        }
        return null;
      } on DioException catch (e) {
        if (e.response?.statusCode == 401 &&
            attempt == 0 &&
            onRefreshToken != null) {
          final refreshed = await onRefreshToken();
          if (refreshed != null && refreshed.isNotEmpty) {
            token = refreshed;
            continue;
          }
        }
        debugPrint('[ResumableDownloader] Byte download error: $e');
        return null;
      } catch (e) {
        debugPrint('[ResumableDownloader] Byte download error: $e');
        return null;
      }
    }
    return null;
  }

  Future<File?> download({
    required String fileUrl,
    required String fileName,
    File? targetFileOverride,
    String? accessToken,
    Future<String?> Function()? onRefreshToken,
    bool verifyHeadOnResume = true,
    Function(double progress)? onProgress,
  }) async {
    try {
      final finalFile = targetFileOverride ??
          File('${(await getApplicationDocumentsDirectory()).path}/$fileName');
      await finalFile.parent.create(recursive: true);
      final partFile = File('${finalFile.path}.part');

      if (await finalFile.exists()) {
        onProgress?.call(1.0);
        return finalFile;
      }

      var token = accessToken;
      int existingLength = 0;
      if (await partFile.exists()) {
        existingLength = await partFile.length();
      }

      if (verifyHeadOnResume && existingLength > 0) {
        final headCheck = await _probeHead(
          fileUrl: fileUrl,
          accessToken: token,
          onRefreshToken: onRefreshToken,
          onTokenUpdated: (next) => token = next,
        );
        if (headCheck == null &&
            await partFile.exists() &&
            existingLength > 0) {
          // If HEAD failed due to auth/403, download GET will handle/abort too.
        } else if (headCheck != null) {
          if (!headCheck.acceptsRanges) {
            await partFile.delete();
            existingLength = 0;
          } else if (headCheck.contentLength != null &&
              existingLength > headCheck.contentLength!) {
            await partFile.delete();
            existingLength = 0;
          }
        }
      }

      for (var attempt = 0; attempt < 3; attempt++) {
        final headers = <String, dynamic>{
          if (token != null && token!.isNotEmpty)
            'Authorization': 'Bearer $token',
          if (existingLength > 0) 'Range': 'bytes=$existingLength-',
        };

        try {
          final response = await _dio.get<ResponseBody>(
            fileUrl,
            options: Options(
              responseType: ResponseType.stream,
              headers: headers,
            ),
          );

          final isPartial = response.statusCode == 206;
          if (!isPartial) {
            existingLength = 0;
          }

          final totalBytes = _resolveTotalBytes(
            response.headers,
            existingLength: existingLength,
            isPartial: isPartial,
          );

          final sink = partFile.openWrite(
            mode: isPartial ? FileMode.append : FileMode.write,
          );
          int received = existingLength;

          try {
            await for (final chunk in response.data!.stream) {
              sink.add(chunk);
              received += chunk.length;
              if (totalBytes > 0) {
                onProgress?.call((received / totalBytes).clamp(0.0, 1.0));
              }
            }
            await sink.flush();
          } finally {
            await sink.close();
          }

          await partFile.rename(finalFile.path);
          onProgress?.call(1.0);
          return finalFile;
        } on DioException catch (e) {
          final status = e.response?.statusCode;
          if (status == 401 && onRefreshToken != null) {
            final refreshed = await onRefreshToken();
            if (refreshed != null && refreshed.isNotEmpty) {
              token = refreshed;
              continue;
            }
          }
          if (status == 416 && existingLength > 0) {
            if (await partFile.exists()) await partFile.delete();
            existingLength = 0;
            continue;
          }
          rethrow;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[ResumableDownloader] Error: $e');
      return null;
    }
  }

  Future<({bool acceptsRanges, int? contentLength})?> _probeHead({
    required String fileUrl,
    required String? accessToken,
    Future<String?> Function()? onRefreshToken,
    void Function(String nextToken)? onTokenUpdated,
  }) async {
    var token = accessToken;
    for (var authAttempt = 0; authAttempt < 2; authAttempt++) {
      try {
        final resp = await _dio.head(
          fileUrl,
          options: Options(
            headers: {
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          ),
        );
        final rangesHeader = resp.headers.value('Accept-Ranges')?.toLowerCase();
        final lengthHeader = resp.headers.value('Content-Length');
        return (
          acceptsRanges: rangesHeader != 'none',
          contentLength: lengthHeader != null ? int.tryParse(lengthHeader) : null,
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 401 &&
            authAttempt == 0 &&
            onRefreshToken != null) {
          final refreshed = await onRefreshToken();
          if (refreshed != null && refreshed.isNotEmpty) {
            token = refreshed;
            onTokenUpdated?.call(refreshed);
            continue;
          }
        }
        return null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  int _resolveTotalBytes(
    Headers headers, {
    required int existingLength,
    required bool isPartial,
  }) {
    if (isPartial) {
      final contentRange = headers.value('Content-Range');
      if (contentRange != null) {
        final slashIdx = contentRange.lastIndexOf('/');
        if (slashIdx != -1) {
          final parsed = int.tryParse(
            contentRange.substring(slashIdx + 1).trim(),
          );
          if (parsed != null && parsed > 0) return parsed;
        }
      }
    }
    final lengthHeader = headers.value('Content-Length');
    final bodyLen = lengthHeader != null ? (int.tryParse(lengthHeader) ?? 0) : 0;
    return bodyLen > 0 ? existingLength + bodyLen : 0;
  }
}
