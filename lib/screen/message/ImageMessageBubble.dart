import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/EncryptedMediaService.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';
import '../../util/AnimatedComponents.dart';

/// Bubble widget for displaying both legacy network images and E2EE compressed
/// encrypted images (SHA-256 verified and decrypted to private local cache).
class ImageMessageBubble extends StatefulWidget {
  final MessageResponse message;
  final bool isMe;
  final Uint8List? localBytes;
  final File? localFile;

  const ImageMessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.localBytes,
    this.localFile,
  });

  @override
  State<ImageMessageBubble> createState() => _ImageMessageBubbleState();
}

class _ImageMessageBubbleState extends State<ImageMessageBubble> {
  File? _decryptedFile;
  Uint8List? _webBytes;
  bool _loading = false;
  bool _failed = false;
  String? _errorText;
  String? _resolvedSignature;

  @override
  void initState() {
    super.initState();
    _syncEncryptedMediaIfNeeded();
  }

  @override
  void didUpdateWidget(covariant ImageMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.id != widget.message.id ||
        oldWidget.message.content != widget.message.content ||
        oldWidget.message.decryptedContent != widget.message.decryptedContent) {
      _syncEncryptedMediaIfNeeded();
    }
  }

  void _syncEncryptedMediaIfNeeded() {
    if ((widget.localBytes != null && widget.localBytes!.isNotEmpty) ||
        (!kIsWeb && widget.localFile != null)) {
      _decryptedFile = null;
      _webBytes = null;
      _loading = false;
      _failed = false;
      _errorText = null;
      _resolvedSignature = null;
      return;
    }

    if (!widget.message.isEncrypted) {
      _decryptedFile = null;
      _webBytes = null;
      _loading = false;
      _failed = false;
      _errorText = null;
      _resolvedSignature = null;
      return;
    }

    final desc = widget.message.encryptedMediaDescriptor;
    if (desc == null) {
      _decryptedFile = null;
      _webBytes = null;
      _loading = false;
      _failed = false;
      _resolvedSignature = null;
      return;
    }

    final sig = '${widget.message.id}:${desc.sha256Checksum}:${desc.mediaUrl}';
    if (_resolvedSignature == sig &&
        ((_decryptedFile != null && _decryptedFile!.existsSync()) ||
            _webBytes != null)) {
      return;
    }
    _resolvedSignature = sig;
    _loadEncryptedImage(desc, sig);
  }

  Future<void> _loadEncryptedImage(
    EncryptedMediaDescriptor desc,
    String sig,
  ) async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
        _errorText = null;
      });
    }

    try {
      if (kIsWeb) {
        final bytes = await EncryptedMediaService.instance
            .resolveDecryptedBytesForWeb(auth, desc);
        if (!mounted || _resolvedSignature != sig) return;
        setState(() {
          _webBytes = bytes;
          _loading = false;
          _failed = bytes == null;
          _errorText = bytes == null ? 'Image unavailable' : null;
        });
      } else {
        final file = await EncryptedMediaService.instance
            .resolveDecryptedFile(auth, desc);
        if (!mounted || _resolvedSignature != sig) return;
        setState(() {
          _decryptedFile = file;
          _loading = false;
          _failed = file == null;
          _errorText = file == null ? 'Image unavailable' : null;
        });
      }
    } on MediaIntegrityException catch (e) {
      if (!mounted || _resolvedSignature != sig) return;
      setState(() {
        _loading = false;
        _failed = true;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted || _resolvedSignature != sig) return;
      setState(() {
        _loading = false;
        _failed = true;
        _errorText = 'Failed to decrypt image';
      });
    }
  }

  void _openFullscreen(Map<String, String>? headers) {
    AnimatedDialog.show(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(8),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              child: _buildFullscreenImage(headers),
            ),
            IconButton(
              icon: const Icon(
                Icons.close,
                color: Colors.white,
                size: 30,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullscreenImage(Map<String, String>? headers) {
    if (widget.localBytes != null && widget.localBytes!.isNotEmpty) {
      return Image.memory(widget.localBytes!, fit: BoxFit.contain);
    }
    if (!kIsWeb &&
        widget.localFile != null &&
        widget.localFile!.existsSync()) {
      return Image.file(widget.localFile!, fit: BoxFit.contain);
    }
    if (widget.message.isEncrypted) {
      if (kIsWeb && _webBytes != null) {
        return Image.memory(_webBytes!, fit: BoxFit.contain);
      }
      if (!kIsWeb && _decryptedFile != null) {
        return Image.file(_decryptedFile!, fit: BoxFit.contain);
      }
    }
    return Image.network(
      widget.message.mediaUrl,
      headers: headers,
      errorBuilder: (context, error, stackTrace) => const Padding(
        padding: EdgeInsets.all(20.0),
        child: Icon(
          Icons.broken_image,
          size: 64,
          color: Colors.white70,
        ),
      ),
    );
  }

  Widget _buildPlaceholderBox({required Widget child}) {
    return Container(
      width: 250,
      height: 180,
      color: widget.isMe
          ? Colors.pink.shade200.withValues(alpha: 0.45)
          : Colors.grey.shade300,
      alignment: Alignment.center,
      child: child,
    );
  }

  Widget _buildThumbnail(Map<String, String>? headers) {
    final hasLocalBytes =
        widget.localBytes != null && widget.localBytes!.isNotEmpty;
    final hasLocalFile =
        !kIsWeb && widget.localFile != null && widget.localFile!.existsSync();
    if (hasLocalBytes || hasLocalFile) {
      final Widget localImg = hasLocalBytes
          ? Image.memory(
              widget.localBytes!,
              width: 250,
              height: 200,
              fit: BoxFit.cover,
            )
          : Image.file(
              widget.localFile!,
              width: 250,
              height: 200,
              fit: BoxFit.cover,
            );
      return GestureDetector(
        onTap: () => _openFullscreen(headers),
        child: Stack(
          alignment: Alignment.center,
          children: [
            localImg,
            if (widget.message.isSending)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.2,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (!widget.message.isEncrypted) {
      return GestureDetector(
        onTap: () => _openFullscreen(headers),
        child: Image.network(
          widget.message.mediaUrl,
          headers: headers,
          width: 250,
          height: 200,
          fit: BoxFit.cover,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return _buildPlaceholderBox(
              child: const CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2,
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) => _buildPlaceholderBox(
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.broken_image, color: Colors.grey, size: 32),
                SizedBox(height: 4),
                Text(
                  "Image unavailable",
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final desc = widget.message.encryptedMediaDescriptor;
    if (desc == null) {
      final rawPlain = widget.message.decryptedContent?.trim();
      if (rawPlain != null &&
          (rawPlain.startsWith('/') ||
              rawPlain.startsWith('http://') ||
              rawPlain.startsWith('https://'))) {
        return GestureDetector(
          onTap: () => _openFullscreen(headers),
          child: Image.network(
            resolveFileUrl(rawPlain),
            headers: headers,
            width: 250,
            height: 200,
            fit: BoxFit.cover,
          ),
        );
      }

      final decryptState = context.select<
          ConversationProvider,
          ({bool decrypting, bool failed, bool missingServerKey})>(
        (p) => (
          decrypting: p.isMessageDecrypting(widget.message.id),
          failed: p.isMessageDecryptionFailed(widget.message.id),
          missingServerKey: p.hasMissingServerE2eeKey,
        ),
      );

      final fgColor = widget.isMe ? Colors.white : Colors.black54;
      if (decryptState.failed && !decryptState.decrypting) {
        return GestureDetector(
          onTap: () {
            final auth = Provider.of<AuthProvider>(context, listen: false);
            context
                .read<ConversationProvider>()
                .retryDecryptMessage(auth, messageId: widget.message.id);
          },
          child: _buildPlaceholderBox(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline_rounded, color: fgColor, size: 28),
                  const SizedBox(height: 6),
                  Text(
                    decryptState.missingServerKey
                        ? 'Encrypted on another device'
                        : 'Unable to decrypt photo',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: fgColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: (widget.isMe ? Colors.white : Colors.black)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sync_rounded, size: 14, color: fgColor),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Tap to sync & retry',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: fgColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return _buildPlaceholderBox(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                color: fgColor,
                strokeWidth: 2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Decrypting photo…',
              style: TextStyle(
                fontSize: 12,
                color: fgColor,
              ),
            ),
          ],
        ),
      );
    }

    if (_loading) {
      return _buildPlaceholderBox(
        child: const CircularProgressIndicator(
          color: Colors.white,
          strokeWidth: 2,
        ),
      );
    }

    if (_failed) {
      return GestureDetector(
        onTap: () => _loadEncryptedImage(desc, _resolvedSignature ?? ''),
        child: _buildPlaceholderBox(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.refresh_rounded, color: Colors.redAccent, size: 32),
                const SizedBox(height: 4),
                Text(
                  _errorText ?? 'Tap to retry',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (kIsWeb && _webBytes != null) {
      return GestureDetector(
        onTap: () => _openFullscreen(headers),
        child: Image.memory(
          _webBytes!,
          width: 250,
          height: 200,
          fit: BoxFit.cover,
        ),
      );
    }

    if (!kIsWeb && _decryptedFile != null) {
      return GestureDetector(
        onTap: () => _openFullscreen(headers),
        child: Image.file(
          _decryptedFile!,
          width: 250,
          height: 200,
          fit: BoxFit.cover,
        ),
      );
    }

    return _buildPlaceholderBox(
      child: const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    final headers = (token != null && token.isNotEmpty)
        ? {'Authorization': 'Bearer $token'}
        : null;

    final timeString = DateTimeHelper.formatTime(widget.message.createdAt);

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: _buildThumbnail(headers),
        ),
        Positioned(
          bottom: 6,
          right: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.message.isEncrypted) ...[
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 11,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 3),
                ],
                Text(
                  timeString,
                  style: const TextStyle(color: Colors.white, fontSize: 10),
                ),
                if (widget.isMe) ...[
                  const SizedBox(width: 3),
                  Icon(
                    widget.message.isRead
                        ? Icons.done_all_rounded
                        : Icons.done_rounded,
                    size: 13,
                    color: widget.message.isRead
                        ? const Color(0xFF7DD3FC)
                        : Colors.white70,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
