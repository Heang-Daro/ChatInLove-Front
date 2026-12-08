import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class CompressedMediaFile {
  final File? file;
  final Uint8List? bytes;
  final String mimeType;
  final bool isTemporary;

  const CompressedMediaFile({
    this.file,
    this.bytes,
    required this.mimeType,
    required this.isTemporary,
  });

  Future<void> disposeTemp() async {
    if (!isTemporary || file == null) return;
    try {
      if (await file!.exists()) {
        await file!.delete();
      }
    } catch (_) {}
  }
}

/// Compresses picked images and videos and strips EXIF / GPS / camera metadata
/// prior to E2EE encryption.
class MediaCompressionService {
  MediaCompressionService._();

  static final MediaCompressionService instance = MediaCompressionService._();

  static const MethodChannel _videoChannel = MethodChannel(
    'com.example.love_in_chat/media_compress',
  );
  static const Uuid _uuid = Uuid();

  /// Compresses an image on mobile/desktop to a temporary JPEG with all EXIF
  /// and GPS tags stripped (`keepExif: false`).
  Future<CompressedMediaFile> compressAndStripImageFile(File input) async {
    final lower = input.path.toLowerCase();
    final isPng = lower.endsWith('.png');
    final isWebp = lower.endsWith('.webp');
    final CompressFormat format;
    final String ext;
    final String mimeType;
    if (isWebp) {
      format = CompressFormat.webp;
      ext = 'webp';
      mimeType = 'image/webp';
    } else if (isPng) {
      // Re-encode PNG via JPEG when large or keep PNG stripped of metadata.
      format = CompressFormat.jpeg;
      ext = 'jpg';
      mimeType = 'image/jpeg';
    } else {
      format = CompressFormat.jpeg;
      ext = 'jpg';
      mimeType = 'image/jpeg';
    }

    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      return CompressedMediaFile(
        file: input,
        mimeType: _fallbackImageMime(lower),
        isTemporary: false,
      );
    }

    try {
      final tmpDir = await getTemporaryDirectory();
      final outPath =
          '${tmpDir.path}${Platform.pathSeparator}cmp_img_${_uuid.v4()}.$ext';
      final compressed = await FlutterImageCompress.compressAndGetFile(
        input.absolute.path,
        outPath,
        minWidth: 1920,
        minHeight: 1920,
        quality: 82,
        autoCorrectionAngle: true,
        keepExif: false,
        format: format,
      );
      if (compressed != null) {
        final outFile = File(compressed.path);
        if (await outFile.exists() && await outFile.length() > 0) {
          return CompressedMediaFile(
            file: outFile,
            mimeType: mimeType,
            isTemporary: true,
          );
        }
      }
    } catch (e) {
      debugPrint('[MediaCompress] Image compression fallback: $e');
    }

    return CompressedMediaFile(
      file: input,
      mimeType: _fallbackImageMime(lower),
      isTemporary: false,
    );
  }

  /// Compresses image bytes and strips EXIF/GPS metadata (used on Web/PWA or
  /// memory-picked images).
  Future<CompressedMediaFile> compressAndStripImageBytes(
    Uint8List bytes, {
    String? fileName,
  }) async {
    final lower = (fileName ?? '').toLowerCase();
    try {
      final compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: 1920,
        minHeight: 1920,
        quality: 82,
        autoCorrectionAngle: true,
        keepExif: false,
        format: CompressFormat.jpeg,
      );
      if (compressed.isNotEmpty) {
        return CompressedMediaFile(
          bytes: compressed,
          mimeType: 'image/jpeg',
          isTemporary: false,
        );
      }
    } catch (e) {
      debugPrint('[MediaCompress] Web/byte image compression fallback: $e');
    }

    return CompressedMediaFile(
      bytes: bytes,
      mimeType: _fallbackImageMime(lower),
      isTemporary: false,
    );
  }

  /// Compresses a video using native Android Media3 Transformer or iOS
  /// AVAssetExportSession (`720p` cap, H.264/AAC MP4) and drops GPS/location atoms.
  Future<CompressedMediaFile> compressAndStripVideoFile(File input) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return CompressedMediaFile(
        file: input,
        mimeType: 'video/mp4',
        isTemporary: false,
      );
    }

    String? outPath;
    try {
      final tmpDir = await getTemporaryDirectory();
      outPath =
          '${tmpDir.path}${Platform.pathSeparator}cmp_vid_${_uuid.v4()}.mp4';
      final resultPath = await _videoChannel.invokeMethod<String>(
        'compressVideo',
        <String, dynamic>{
          'inputPath': input.absolute.path,
          'outputPath': outPath,
        },
      );
      if (resultPath != null && resultPath.isNotEmpty) {
        final outFile = File(resultPath);
        if (await outFile.exists() && await outFile.length() > 0) {
          return CompressedMediaFile(
            file: outFile,
            mimeType: 'video/mp4',
            isTemporary: true,
          );
        }
      }
    } catch (e) {
      debugPrint('[MediaCompress] Video compression fallback: $e');
      if (outPath != null) {
        try {
          final partial = File(outPath);
          if (await partial.exists()) await partial.delete();
        } catch (_) {}
      }
    }

    return CompressedMediaFile(
      file: input,
      mimeType: 'video/mp4',
      isTemporary: false,
    );
  }

  String _fallbackImageMime(String lower) {
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
