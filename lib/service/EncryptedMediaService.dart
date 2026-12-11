import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_pkg;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../api/api.dart';
import '../provider/AuthProvider.dart';
import 'ResumableDownloader.dart';

class MediaIntegrityException implements Exception {
  final String message;
  const MediaIntegrityException(this.message);

  @override
  String toString() => 'MediaIntegrityException: $message';
}

class EncryptedMediaDescriptor {
  static const String kindValue = 'e2ee_media';

  final int version;
  final String mediaUrl;
  final String aesKey;
  final String iv;
  final String sha256Checksum;
  final String mimeType;
  final int fileSize;
  final int plainSize;
  final int chunkSize;

  const EncryptedMediaDescriptor({
    this.version = 1,
    required this.mediaUrl,
    required this.aesKey,
    required this.iv,
    required this.sha256Checksum,
    required this.mimeType,
    required this.fileSize,
    required this.plainSize,
    this.chunkSize = EncryptedMediaService.defaultChunkSize,
  });

  String get fileExtension {
    final lower = mimeType.toLowerCase().trim();
    if (lower == 'image/png') return '.png';
    if (lower == 'image/webp') return '.webp';
    if (lower == 'video/mp4' || lower == 'video/quicktime') return '.mp4';
    if (lower.startsWith('video/')) return '.mp4';
    if (lower.startsWith('image/')) return '.jpg';
    return '.bin';
  }

  Map<String, dynamic> toJson() => {
        'v': version,
        'kind': kindValue,
        'mediaUrl': mediaUrl,
        'aesKey': aesKey,
        'iv': iv,
        'sha256Checksum': sha256Checksum,
        'mimeType': mimeType,
        'fileSize': fileSize,
        'plainSize': plainSize,
        'chunkSize': chunkSize,
      };

  String toJsonString() => jsonEncode(toJson());

  static EncryptedMediaDescriptor? tryParse(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map['kind']?.toString() != kindValue) return null;

      final mediaUrl = map['mediaUrl']?.toString().trim() ?? '';
      final aesKey = map['aesKey']?.toString().trim() ?? '';
      final iv = map['iv']?.toString().trim() ?? '';
      final sha =
          (map['sha256Checksum']?.toString().trim() ?? '').toLowerCase();
      final mime =
          map['mimeType']?.toString().trim() ?? 'application/octet-stream';
      final fileSize = map['fileSize'] is num
          ? (map['fileSize'] as num).toInt()
          : int.tryParse(map['fileSize']?.toString() ?? '') ?? 0;
      final plainSize = map['plainSize'] is num
          ? (map['plainSize'] as num).toInt()
          : int.tryParse(map['plainSize']?.toString() ?? '') ?? 0;
      final chunkSize = map['chunkSize'] is num
          ? (map['chunkSize'] as num).toInt()
          : int.tryParse(map['chunkSize']?.toString() ?? '') ??
              EncryptedMediaService.defaultChunkSize;
      final version = map['v'] is num ? (map['v'] as num).toInt() : 1;

      if (mediaUrl.isEmpty ||
          aesKey.isEmpty ||
          iv.isEmpty ||
          sha.length != 64 ||
          chunkSize <= 0) {
        return null;
      }

      return EncryptedMediaDescriptor(
        version: version,
        mediaUrl: mediaUrl,
        aesKey: aesKey,
        iv: iv,
        sha256Checksum: sha,
        mimeType: mime,
        fileSize: fileSize,
        plainSize: plainSize,
        chunkSize: chunkSize,
      );
    } catch (_) {
      return null;
    }
  }
}

class EncryptedBlobResult {
  final File? encryptedFile;
  final Uint8List? encryptedBytes;
  final String aesKeyBase64;
  final String ivBase64;
  final String sha256Checksum;
  final String mimeType;
  final int encryptedSize;
  final int plainSize;
  final int chunkSize;

  const EncryptedBlobResult({
    this.encryptedFile,
    this.encryptedBytes,
    required this.aesKeyBase64,
    required this.ivBase64,
    required this.sha256Checksum,
    required this.mimeType,
    required this.encryptedSize,
    required this.plainSize,
    required this.chunkSize,
  });

  EncryptedMediaDescriptor buildDescriptor(String mediaUrl) {
    return EncryptedMediaDescriptor(
      mediaUrl: mediaUrl,
      aesKey: aesKeyBase64,
      iv: ivBase64,
      sha256Checksum: sha256Checksum,
      mimeType: mimeType,
      fileSize: encryptedSize,
      plainSize: plainSize,
      chunkSize: chunkSize,
    );
  }

  Future<void> disposeTempEncryptedFile() async {
    if (encryptedFile == null) return;
    try {
      if (await encryptedFile!.exists()) {
        await encryptedFile!.delete();
      }
    } catch (_) {}
  }
}

class _DigestAccumulator implements Sink<crypto_pkg.Digest> {
  crypto_pkg.Digest? value;

  @override
  void add(crypto_pkg.Digest data) => value = data;

  @override
  void close() {}
}

Uint8List _deriveChunkNonce(Uint8List baseIv, int chunkIndex) {
  final nonce = Uint8List.fromList(baseIv);
  var rem = chunkIndex;
  for (int b = 11; b >= 4 && rem > 0; b--) {
    nonce[b] ^= rem & 0xff;
    rem ~/= 256;
  }
  return nonce;
}

Uint8List _buildChunkAad(int chunkIndex, bool isLastChunk) {
  final aad = Uint8List(9);
  var rem = chunkIndex;
  for (int b = 7; b >= 0 && rem > 0; b--) {
    aad[b] = rem & 0xff;
    rem ~/= 256;
  }
  aad[8] = isLastChunk ? 1 : 0;
  return aad;
}

bool _constantTimeEqualsHex(String a, String b) {
  final left = a.trim().toLowerCase();
  final right = b.trim().toLowerCase();
  if (left.length != right.length) return false;
  var diff = 0;
  for (int i = 0; i < left.length; i++) {
    diff |= left.codeUnitAt(i) ^ right.codeUnitAt(i);
  }
  return diff == 0;
}

/// Pure-chunked AES-256-GCM encryption + single-pass SHA-256 on files.
/// Safe to invoke inside `Isolate.run`.
Future<({int encryptedSize, int plainSize, String sha256Hex})>
    encryptFileChunked({
  required String inputPath,
  required String outputPath,
  required Uint8List keyBytes,
  required Uint8List baseIvBytes,
  int chunkSize = EncryptedMediaService.defaultChunkSize,
}) async {
  final cipher = AesGcm.with256bits(nonceLength: 12);
  final secretKey = SecretKey(keyBytes);

  final inFile = File(inputPath);
  final outFile = File(outputPath);
  await outFile.parent.create(recursive: true);

  final plainSize = await inFile.length();
  final totalChunks = plainSize == 0 ? 1 : (plainSize + chunkSize - 1) ~/ chunkSize;

  final digestSink = _DigestAccumulator();
  final hasher = crypto_pkg.sha256.startChunkedConversion(digestSink);

  final rafIn = await inFile.open(mode: FileMode.read);
  final rafOut = await outFile.open(mode: FileMode.write);
  int encryptedSize = 0;

  try {
    for (int chunkIndex = 0; chunkIndex < totalChunks; chunkIndex++) {
      final remaining = plainSize - (chunkIndex * chunkSize);
      final readLen = plainSize == 0 ? 0 : min(chunkSize, remaining);
      final plainChunk =
          readLen == 0 ? Uint8List(0) : await rafIn.read(readLen);

      final nonce = _deriveChunkNonce(baseIvBytes, chunkIndex);
      final isLast = chunkIndex == totalChunks - 1;
      final aad = _buildChunkAad(chunkIndex, isLast);

      final box = await cipher.encrypt(
        plainChunk,
        secretKey: secretKey,
        nonce: nonce,
        aad: aad,
      );

      final record = Uint8List(box.cipherText.length + box.mac.bytes.length);
      record.setRange(0, box.cipherText.length, box.cipherText);
      record.setRange(box.cipherText.length, record.length, box.mac.bytes);

      await rafOut.writeFrom(record);
      hasher.add(record);
      encryptedSize += record.length;
    }

    await rafOut.flush();
    hasher.close();
    final checksum = digestSink.value!.toString().toLowerCase();
    return (
      encryptedSize: encryptedSize,
      plainSize: plainSize,
      sha256Hex: checksum,
    );
  } catch (e) {
    try {
      await rafOut.close();
      if (await outFile.exists()) await outFile.delete();
    } catch (_) {}
    rethrow;
  } finally {
    try {
      await rafIn.close();
    } catch (_) {}
    try {
      await rafOut.close();
    } catch (_) {}
  }
}

/// Verifies full-file SHA-256 over the encrypted `.enc` blob FIRST, then
/// stream-decrypts chunks verifying each GCM tag & AAD (`chunkIndex || isLast`).
/// Safe to invoke inside `Isolate.run`.
Future<int> verifyAndDecryptFileChunked({
  required String encPath,
  required String outputPath,
  required Uint8List keyBytes,
  required Uint8List baseIvBytes,
  required String expectedSha256,
  int chunkSize = EncryptedMediaService.defaultChunkSize,
}) async {
  final encFile = File(encPath);
  if (!await encFile.exists()) {
    throw const MediaIntegrityException('Encrypted blob missing on disk.');
  }

  final encSize = await encFile.length();
  if (encSize < EncryptedMediaService.gcmTagBytes) {
    throw const MediaIntegrityException('Encrypted blob is truncated.');
  }

  // Step A: Verify ciphertext integrity before performing decryption.
  final actualDigest = await crypto_pkg.sha256.bind(encFile.openRead()).first;
  if (!_constantTimeEqualsHex(actualDigest.toString(), expectedSha256)) {
    throw const MediaIntegrityException(
      'SHA-256 integrity verification failed.',
    );
  }

  // Step B: Stream decrypt records of up to (chunkSize + 16) bytes.
  final cipher = AesGcm.with256bits(nonceLength: 12);
  final secretKey = SecretKey(keyBytes);
  final encRecSize = chunkSize + EncryptedMediaService.gcmTagBytes;
  final totalRecords = max(1, (encSize + encRecSize - 1) ~/ encRecSize);

  final outFile = File(outputPath);
  await outFile.parent.create(recursive: true);

  final rafIn = await encFile.open(mode: FileMode.read);
  final rafOut = await outFile.open(mode: FileMode.write);
  int plainSize = 0;

  try {
    for (int chunkIndex = 0; chunkIndex < totalRecords; chunkIndex++) {
      final remaining = encSize - (chunkIndex * encRecSize);
      final readLen = min(encRecSize, remaining);
      final record = await rafIn.read(readLen);
      if (record.length < EncryptedMediaService.gcmTagBytes) {
        throw const MediaIntegrityException('Corrupt encrypted chunk frame.');
      }

      final ctLen = record.length - EncryptedMediaService.gcmTagBytes;
      final ct = Uint8List.sublistView(record, 0, ctLen);
      final mac = Mac(Uint8List.sublistView(record, ctLen, record.length));

      final nonce = _deriveChunkNonce(baseIvBytes, chunkIndex);
      final isLast = chunkIndex == totalRecords - 1;
      final aad = _buildChunkAad(chunkIndex, isLast);

      final plainChunk = await cipher.decrypt(
        SecretBox(ct, nonce: nonce, mac: mac),
        secretKey: secretKey,
        aad: aad,
      );

      if (plainChunk.isNotEmpty) {
        await rafOut.writeFrom(plainChunk);
        plainSize += plainChunk.length;
      }
    }

    await rafOut.flush();
    return plainSize;
  } on MediaIntegrityException {
    try {
      await rafOut.close();
      if (await outFile.exists()) await outFile.delete();
    } catch (_) {}
    rethrow;
  } catch (e) {
    try {
      await rafOut.close();
      if (await outFile.exists()) await outFile.delete();
    } catch (_) {}
    throw MediaIntegrityException('AEAD chunk decryption failed: $e');
  } finally {
    try {
      await rafIn.close();
    } catch (_) {}
    try {
      await rafOut.close();
    } catch (_) {}
  }
}

/// Manages "Compress-then-Encrypt" streaming AES-256-GCM media encryption,
/// SHA-256 verification, and isolated private decrypted caching.
class EncryptedMediaService {
  EncryptedMediaService._();

  static final EncryptedMediaService instance = EncryptedMediaService._();

  static const int defaultChunkSize = 262144; // 256 KiB plaintext chunks
  static const int gcmTagBytes = 16;
  static const int aesKeyBytes = 32;
  static const int ivBytes = 12;
  static const Uuid _uuid = Uuid();

  final Map<String, Future<File?>> _inflightFileResolutions = {};
  final Map<String, Future<Uint8List?>> _inflightWebResolutions = {};
  final Map<String, Uint8List> _webMemoryCache = {};
  final Dio _webDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 25),
      receiveTimeout: const Duration(seconds: 120),
    ),
  );

  @visibleForTesting
  String? debugBaseCacheDirOverride;

  void clearMemoryCaches() {
    _inflightFileResolutions.clear();
    _inflightWebResolutions.clear();
    _webMemoryCache.clear();
  }

  Uint8List _secureRandomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  static Future<({int encryptedSize, int plainSize, String sha256Hex})>
      _runIsolateEncrypt({
    required String inputPath,
    required String outputPath,
    required Uint8List keyBytes,
    required Uint8List baseIvBytes,
    required int chunkSize,
  }) {
    return Isolate.run(
      () => encryptFileChunked(
        inputPath: inputPath,
        outputPath: outputPath,
        keyBytes: keyBytes,
        baseIvBytes: baseIvBytes,
        chunkSize: chunkSize,
      ),
    );
  }

  static Future<int> _runIsolateDecrypt({
    required String encPath,
    required String outputPath,
    required Uint8List keyBytes,
    required Uint8List baseIvBytes,
    required String expectedSha256,
    required int chunkSize,
  }) {
    return Isolate.run(
      () => verifyAndDecryptFileChunked(
        encPath: encPath,
        outputPath: outputPath,
        keyBytes: keyBytes,
        baseIvBytes: baseIvBytes,
        expectedSha256: expectedSha256,
        chunkSize: chunkSize,
      ),
    );
  }

  /// Generates a fresh 256-bit key + 12-byte IV, chunk-encrypts [plainFile]
  /// into a temporary `.enc` file inside a background isolate, and computes
  /// its single-pass SHA-256 checksum.
  Future<EncryptedBlobResult> encryptFileToTempBlob(
    File plainFile, {
    required String mimeType,
    int chunkSize = defaultChunkSize,
  }) async {
    final keyBytes = _secureRandomBytes(aesKeyBytes);
    final baseIv = _secureRandomBytes(ivBytes);

    final tmpDir = debugBaseCacheDirOverride != null
        ? Directory(debugBaseCacheDirOverride!)
        : await getTemporaryDirectory();
    final outPath =
        '${tmpDir.path}${Platform.pathSeparator}e2ee_out_${_uuid.v4()}.enc';
    final inPath = plainFile.absolute.path;

    final inPathStr = inPath;
    final outPathStr = outPath;
    final keyBytesLocal = keyBytes;
    final baseIvLocal = baseIv;
    final chunkSizeLocal = chunkSize;

    final stats = await _runIsolateEncrypt(
      inputPath: inPathStr,
      outputPath: outPathStr,
      keyBytes: keyBytesLocal,
      baseIvBytes: baseIvLocal,
      chunkSize: chunkSizeLocal,
    );

    return EncryptedBlobResult(
      encryptedFile: File(outPath),
      aesKeyBase64: base64Encode(keyBytes),
      ivBase64: base64Encode(baseIv),
      sha256Checksum: stats.sha256Hex,
      mimeType: mimeType,
      encryptedSize: stats.encryptedSize,
      plainSize: stats.plainSize,
      chunkSize: chunkSize,
    );
  }

  /// In-memory / WebCrypto chunked encryption helper (used on Flutter Web).
  Future<EncryptedBlobResult> encryptBytesChunked(
    Uint8List plainBytes, {
    required String mimeType,
    int chunkSize = defaultChunkSize,
  }) async {
    final keyBytes = _secureRandomBytes(aesKeyBytes);
    final baseIv = _secureRandomBytes(ivBytes);
    final cipher = AesGcm.with256bits(nonceLength: 12);
    final secretKey = SecretKey(keyBytes);

    final plainSize = plainBytes.length;
    final totalChunks =
        plainSize == 0 ? 1 : (plainSize + chunkSize - 1) ~/ chunkSize;

    final digestSink = _DigestAccumulator();
    final hasher = crypto_pkg.sha256.startChunkedConversion(digestSink);
    final builder = BytesBuilder(copy: false);

    for (int chunkIndex = 0; chunkIndex < totalChunks; chunkIndex++) {
      final start = chunkIndex * chunkSize;
      final end = min(plainSize, start + chunkSize);
      final slice =
          plainSize == 0 ? Uint8List(0) : Uint8List.sublistView(plainBytes, start, end);

      final nonce = _deriveChunkNonce(baseIv, chunkIndex);
      final isLast = chunkIndex == totalChunks - 1;
      final aad = _buildChunkAad(chunkIndex, isLast);

      final box = await cipher.encrypt(
        slice,
        secretKey: secretKey,
        nonce: nonce,
        aad: aad,
      );

      final record = Uint8List(box.cipherText.length + box.mac.bytes.length);
      record.setRange(0, box.cipherText.length, box.cipherText);
      record.setRange(box.cipherText.length, record.length, box.mac.bytes);

      builder.add(record);
      hasher.add(record);
    }

    hasher.close();
    final encBytes = builder.takeBytes();

    return EncryptedBlobResult(
      encryptedBytes: encBytes,
      aesKeyBase64: base64Encode(keyBytes),
      ivBase64: base64Encode(baseIv),
      sha256Checksum: digestSink.value!.toString().toLowerCase(),
      mimeType: mimeType,
      encryptedSize: encBytes.length,
      plainSize: plainSize,
      chunkSize: chunkSize,
    );
  }

  /// Verifies SHA-256 and decrypts chunk-framed bytes (used on Flutter Web).
  Future<Uint8List> verifyAndDecryptBytesChunked({
    required Uint8List encryptedBytes,
    required EncryptedMediaDescriptor descriptor,
  }) async {
    if (encryptedBytes.length < gcmTagBytes) {
      throw const MediaIntegrityException('Encrypted blob is truncated.');
    }

    final actualSha = crypto_pkg.sha256.convert(encryptedBytes).toString();
    if (!_constantTimeEqualsHex(actualSha, descriptor.sha256Checksum)) {
      throw const MediaIntegrityException(
        'SHA-256 integrity verification failed.',
      );
    }

    final keyBytes = base64Decode(descriptor.aesKey);
    final baseIv = base64Decode(descriptor.iv);
    if (keyBytes.length != aesKeyBytes || baseIv.length != ivBytes) {
      throw const MediaIntegrityException('Invalid E2EE media key or IV.');
    }

    final cipher = AesGcm.with256bits(nonceLength: 12);
    final secretKey = SecretKey(keyBytes);
    final chunkSize = descriptor.chunkSize;
    final encRecSize = chunkSize + gcmTagBytes;
    final totalRecords =
        max(1, (encryptedBytes.length + encRecSize - 1) ~/ encRecSize);
    final out = BytesBuilder(copy: false);

    for (int chunkIndex = 0; chunkIndex < totalRecords; chunkIndex++) {
      final start = chunkIndex * encRecSize;
      final end = min(encryptedBytes.length, start + encRecSize);
      final record = Uint8List.sublistView(encryptedBytes, start, end);
      if (record.length < gcmTagBytes) {
        throw const MediaIntegrityException('Corrupt encrypted chunk frame.');
      }

      final ctLen = record.length - gcmTagBytes;
      final ct = Uint8List.sublistView(record, 0, ctLen);
      final mac = Mac(Uint8List.sublistView(record, ctLen, record.length));

      final nonce = _deriveChunkNonce(baseIv, chunkIndex);
      final isLast = chunkIndex == totalRecords - 1;
      final aad = _buildChunkAad(chunkIndex, isLast);

      try {
        final plainChunk = await cipher.decrypt(
          SecretBox(ct, nonce: nonce, mac: mac),
          secretKey: secretKey,
          aad: aad,
        );
        if (plainChunk.isNotEmpty) {
          out.add(plainChunk);
        }
      } catch (e) {
        throw MediaIntegrityException('AEAD chunk decryption failed: $e');
      }
    }

    return out.takeBytes();
  }

  // ---------------------------------------------------------------------------
  // Private Sandbox Decrypted Cache & Lifecycle
  // ---------------------------------------------------------------------------

  String _safeScope(String userId) =>
      userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  Future<Directory?> getCacheRootDirectory() async {
    if (kIsWeb) return null;
    final basePath = debugBaseCacheDirOverride ??
        (await getApplicationSupportDirectory()).path;
    final root = Directory(
      '$basePath${Platform.pathSeparator}e2ee_media_cache',
    );
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    final nomedia = File('${root.path}${Platform.pathSeparator}.nomedia');
    if (!await nomedia.exists()) {
      try {
        await nomedia.create();
      } catch (_) {}
    }
    return root;
  }

  Future<Directory?> _userCacheDir(String userId) async {
    final root = await getCacheRootDirectory();
    if (root == null) return null;
    final dir = Directory(
      '${root.path}${Platform.pathSeparator}${_safeScope(userId)}',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> clearUserCache(String userId) async {
    clearMemoryCaches();
    if (kIsWeb || userId.trim().isEmpty) return;
    try {
      final root = await getCacheRootDirectory();
      if (root == null) return;
      final dir = Directory(
        '${root.path}${Platform.pathSeparator}${_safeScope(userId.trim())}',
      );
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[EncryptedMedia] Cache cleanup error: $e');
    }
  }

  Future<File?> getCachedDecryptedFile({
    required String userId,
    required EncryptedMediaDescriptor descriptor,
  }) async {
    if (kIsWeb || userId.isEmpty) return null;
    final userDir = await _userCacheDir(userId);
    if (userDir == null) return null;
    final cached = File(
      '${userDir.path}${Platform.pathSeparator}${descriptor.sha256Checksum}${descriptor.fileExtension}',
    );
    if (await cached.exists() && await cached.length() > 0) {
      return cached;
    }
    return null;
  }

  /// Stores a copy of the sender's own compressed plaintext file into private
  /// cache immediately so the sender never re-downloads what it just uploaded.
  Future<void> precacheSenderPlainFile({
    required String userId,
    required File compressedPlainFile,
    required EncryptedMediaDescriptor descriptor,
  }) async {
    if (kIsWeb || userId.isEmpty) return;
    try {
      final userDir = await _userCacheDir(userId);
      if (userDir == null) return;
      final target = File(
        '${userDir.path}${Platform.pathSeparator}${descriptor.sha256Checksum}${descriptor.fileExtension}',
      );
      if (!await target.exists() || await target.length() == 0) {
        await compressedPlainFile.copy(target.path);
      }
    } catch (e) {
      debugPrint('[EncryptedMedia] Sender precache skipped: $e');
    }
  }

  void precacheSenderWebBytes({
    required String userId,
    required Uint8List plainBytes,
    required EncryptedMediaDescriptor descriptor,
  }) {
    if (userId.isEmpty) return;
    final key = '$userId:${descriptor.sha256Checksum}';
    _webMemoryCache[key] = plainBytes;
  }

  /// Receiver flow (mobile/desktop):
  /// 1) Check private decrypted cache
  /// 2) Download encrypted blob to temp `.enc`
  /// 3) Verify SHA-256 checksum BEFORE decryption
  /// 4) Stream-decrypt chunks inside `Isolate.run`
  /// 5) Atomically promote decrypted file to private cache and delete `.enc`
  Future<File?> resolveDecryptedFile(
    AuthProvider authProvider,
    EncryptedMediaDescriptor descriptor, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) return null;
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty) return null;

    final existing = await getCachedDecryptedFile(
      userId: userId,
      descriptor: descriptor,
    );
    if (existing != null) {
      onProgress?.call(1.0);
      return existing;
    }

    final inflightKey =
        '$userId:${descriptor.sha256Checksum}:${descriptor.mediaUrl}';
    final existingTask = _inflightFileResolutions[inflightKey];
    if (existingTask != null) {
      return existingTask;
    }

    final future = () async {
      final userDir = await _userCacheDir(userId);
      if (userDir == null) return null;

      final finalFile = File(
        '${userDir.path}${Platform.pathSeparator}${descriptor.sha256Checksum}${descriptor.fileExtension}',
      );
      final tmpDir = Directory(
        '${userDir.path}${Platform.pathSeparator}.tmp',
      );
      if (!await tmpDir.exists()) {
        await tmpDir.create(recursive: true);
      }

      final encFile = File(
        '${tmpDir.path}${Platform.pathSeparator}${descriptor.sha256Checksum}.enc',
      );
      final decTmpFile = File(
        '${tmpDir.path}${Platform.pathSeparator}${descriptor.sha256Checksum}.${_uuid.v4()}.dec.tmp',
      );

      try {
        final resolvedUrl = resolveFileUrl(descriptor.mediaUrl);
        File? downloaded = await ResumableDownloader().download(
          fileUrl: resolvedUrl,
          fileName: encFile.uri.pathSegments.last,
          targetFileOverride: encFile,
          accessToken: authProvider.accessToken,
          onRefreshToken: () async {
            final ok = await authProvider.refreshAccessToken();
            return ok ? authProvider.accessToken : null;
          },
          onProgress: (p) => onProgress?.call(p * 0.85),
        );
        if (downloaded == null || !await downloaded.exists()) {
          final fallbackBytes = await ResumableDownloader().downloadBytes(
            fileUrl: resolvedUrl,
            accessToken: authProvider.accessToken,
            onRefreshToken: () async {
              final ok = await authProvider.refreshAccessToken();
              return ok ? authProvider.accessToken : null;
            },
          );
          if (fallbackBytes != null && fallbackBytes.isNotEmpty) {
            await encFile.writeAsBytes(fallbackBytes, flush: true);
            downloaded = encFile;
            onProgress?.call(0.85);
          }
        }
        if (downloaded == null || !await downloaded.exists()) {
          return null;
        }
        final encryptedBlobPath = downloaded.path;

        final keyBytes = base64Decode(descriptor.aesKey);
        final ivRaw = base64Decode(descriptor.iv);
        if (keyBytes.length != aesKeyBytes || ivRaw.length != ivBytes) {
          throw const MediaIntegrityException('Invalid E2EE media key or IV.');
        }

        final encryptedBlobPathStr = encryptedBlobPath;
        final decTmpFilePathStr = decTmpFile.path;
        final keyBytesLocal = keyBytes;
        final ivRawLocal = ivRaw;
        final expectedSha256Str = descriptor.sha256Checksum;
        final chunkSizeLocal = descriptor.chunkSize;

        await _runIsolateDecrypt(
          encPath: encryptedBlobPathStr,
          outputPath: decTmpFilePathStr,
          keyBytes: keyBytesLocal,
          baseIvBytes: ivRawLocal,
          expectedSha256: expectedSha256Str,
          chunkSize: chunkSizeLocal,
        );

        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await decTmpFile.rename(finalFile.path);
        onProgress?.call(1.0);
        return finalFile;
      } on MediaIntegrityException catch (e) {
        debugPrint('[EncryptedMedia] Integrity rejection: $e');
        rethrow;
      } catch (e) {
        debugPrint('[EncryptedMedia] Resolve error: $e');
        return null;
      } finally {
        try {
          if (await encFile.exists()) await encFile.delete();
        } catch (_) {}
        try {
          if (await decTmpFile.exists()) await decTmpFile.delete();
        } catch (_) {}
      }
    }();

    _inflightFileResolutions[inflightKey] = future;
    future.whenComplete(() => _inflightFileResolutions.remove(inflightKey));
    return future;
  }

  /// Receiver flow for Flutter Web/PWA (in-memory only, SHA-256 verified first).
  Future<Uint8List?> resolveDecryptedBytesForWeb(
    AuthProvider authProvider,
    EncryptedMediaDescriptor descriptor,
  ) async {
    final userId = authProvider.currentUserId?.trim() ?? '';
    if (userId.isEmpty) return null;

    final cacheKey = '$userId:${descriptor.sha256Checksum}';
    final cached = _webMemoryCache[cacheKey];
    if (cached != null) return cached;

    final inflight = _inflightWebResolutions[cacheKey];
    if (inflight != null) return inflight;

    final future = () async {
      var token = authProvider.accessToken;
      final url = resolveFileUrl(descriptor.mediaUrl);
      Response<List<int>>? resp;
      for (var authAttempt = 0; authAttempt < 2; authAttempt++) {
        try {
          resp = await _webDio.get<List<int>>(
            url,
            options: Options(
              responseType: ResponseType.bytes,
              headers: {
                if (token != null && token.isNotEmpty)
                  'Authorization': 'Bearer $token',
              },
            ),
          );
          break;
        } on DioException catch (e) {
          if (e.response?.statusCode == 401 && authAttempt == 0) {
            final refreshed = await authProvider.refreshAccessToken();
            if (refreshed) {
              token = authProvider.accessToken;
              continue;
            }
          }
          rethrow;
        }
      }
      final data = resp?.data;
      if (data == null || data.isEmpty) return null;

      final plain = await verifyAndDecryptBytesChunked(
        encryptedBytes: Uint8List.fromList(data),
        descriptor: descriptor,
      );
      while (_webMemoryCache.length >= 24) {
        _webMemoryCache.remove(_webMemoryCache.keys.first);
      }
      _webMemoryCache[cacheKey] = plain;
      return plain;
    }();

    _inflightWebResolutions[cacheKey] = future;
    future.whenComplete(() => _inflightWebResolutions.remove(cacheKey));
    return future;
  }
}
