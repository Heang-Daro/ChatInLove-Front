import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/service/ResumableDownloader.dart';
import 'package:love_in_chat/service/media_blob_url.dart';

/// Bubble widget for displaying file attachments (using authenticated
/// `ResumableDownloader` fetches for `/api/media/files/{opaqueId}` endpoints).
class FileMessageBubble extends StatefulWidget {
  final MessageResponse message;
  final bool isMe;

  const FileMessageBubble({
    super.key,
    required this.message,
    required this.isMe,
  });

  @override
  State<FileMessageBubble> createState() => _FileMessageBubbleState();
}

class _FileMessageBubbleState extends State<FileMessageBubble> {
  bool _downloading = false;

  String _guessMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.zip')) return 'application/zip';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.m4a')) return 'audio/m4a';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    return 'application/octet-stream';
  }

  String _formatBytes(num bytes) {
    if (bytes < 1024) return '${bytes.round()} B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(1)} MB';
  }

  String _resolveRawUrl() {
    if (widget.message.mediaUrl.isNotEmpty) return widget.message.mediaUrl;
    if (widget.message.content.isNotEmpty) return widget.message.content;
    return widget.message.metadata?.fileUrl ?? '';
  }

  String _displayFileName() {
    final metaName = widget.message.metadata?.fileName?.trim();
    if (metaName != null && metaName.isNotEmpty) return metaName;
    return fileNameFromUrl(_resolveRawUrl());
  }

  Future<void> _openFile() async {
    if (_downloading) return;
    final resolved = resolveFileUrl(_resolveRawUrl());
    final uri = Uri.tryParse(resolved);
    if (uri == null) return;
    final messenger = ScaffoldMessenger.of(context);

    AuthProvider? auth;
    try {
      auth = Provider.of<AuthProvider>(context, listen: false);
    } catch (_) {
      auth = null;
    }

    if (auth == null || !ResumableDownloader.requiresBackendAuth(resolved)) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Unable to open file link')),
        );
      }
      return;
    }

    final authed = auth;
    setState(() => _downloading = true);
    try {
      final safeName =
          _displayFileName().replaceAll(
            RegExp(r'[^a-zA-Z0-9._-]'),
            '_',
          );
      final label = safeName.isNotEmpty
          ? safeName
          : 'file_${resolved.hashCode.toUnsigned(32)}';

      Future<String?> refreshToken() async {
        final ok = await authed.refreshAccessToken();
        return ok ? authed.accessToken : null;
      }

      if (kIsWeb) {
        final bytes = await ResumableDownloader().downloadBytes(
          fileUrl: resolved,
          accessToken: authed.accessToken,
          onRefreshToken: refreshToken,
        );
        if (!mounted) return;
        if (bytes == null || bytes.isEmpty) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Unable to download file')),
          );
          return;
        }
        final blobUrl = createMediaBlobUrl(bytes, _guessMimeType(label));
        if (blobUrl == null) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Unable to open downloaded file')),
          );
          return;
        }
        final opened = await launchUrl(
          Uri.parse(blobUrl),
          mode: LaunchMode.externalApplication,
        );
        unawaited(
          Future.delayed(
            const Duration(seconds: 60),
            () => revokeMediaBlobUrl(blobUrl),
          ),
        );
        if (!opened && mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Unable to open file link')),
          );
        }
        return;
      }

      final tmpDir = await getTemporaryDirectory();
      final targetFile = File(
        '${tmpDir.path}${Platform.pathSeparator}file_downloads${Platform.pathSeparator}${resolved.hashCode.toUnsigned(32)}_$label',
      );
      final file = await ResumableDownloader().download(
        fileUrl: resolved,
        fileName: label,
        targetFileOverride: targetFile,
        accessToken: authed.accessToken,
        onRefreshToken: refreshToken,
      );
      if (!mounted) return;
      if (file == null || !await file.exists()) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Unable to download file')),
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)]),
      );
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Unable to open file')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _downloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fileName = _displayFileName();
    final isMe = widget.isMe;
    final mime = (widget.message.metadata?.mimeType ?? '').toLowerCase();
    final isPdf =
        mime.contains('pdf') || fileName.toLowerCase().endsWith('.pdf');
    final fileSize = widget.message.metadata?.fileSize;
    final subtitleText = _downloading
        ? 'Downloading...'
        : (fileSize != null
            ? '${isPdf ? 'PDF' : 'Document'} • ${_formatBytes(fileSize)}'
            : (isPdf ? 'PDF Document' : 'Attachment Document'));

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _openFile,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isMe ? Colors.white24 : Colors.pink.shade50,
              borderRadius: BorderRadius.circular(12),
            ),
            child: _downloading
                ? SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: isMe ? Colors.white : Colors.pinkAccent,
                    ),
                  )
                : Icon(
                    isPdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.insert_drive_file_rounded,
                    color: isMe ? Colors.white : Colors.pinkAccent,
                    size: 26,
                  ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isMe
                        ? Colors.white
                        : Theme.of(context).textTheme.bodyLarge?.color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleText,
                  style: TextStyle(
                    fontSize: 11,
                    color: isMe ? Colors.white70 : Colors.grey,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
