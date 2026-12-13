import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/speech_service.dart';
import 'message_shortcuts.dart';

/// Chat input bar.
///  - Voice note : tap the mic to START recording, tap the send button (or the
///                 mic again) to STOP and send, tap the bin to cancel.
///  - Attach     : Telegram-style grid sheet + location sheet.
///  - Shortcuts  : type '#' to get suggestions (#bold{..}, #italic{..},
///                 #loop3{..} ...). Valid keys are highlighted (use a
///                 ShortcutTextController) and converted when sending.
class ConversationInput extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback? onLikePressed;
  final bool isRecording;
  final Stream<double>? amplitudeStream;

  // Voice recording callbacks
  final Future<void> Function()? onStartRecording;
  final Future<void> Function()? onStopAndSendRecording;
  final Future<void> Function()? onCancelRecording;

  // Media attachment callbacks
  final VoidCallback? onSendImage;   // Photo from gallery
  final VoidCallback? onSendCamera;  // Take photo with the camera
  final VoidCallback? onSendVideo;   // Video from gallery
  final VoidCallback? onSendCameraVideo; // Record video with the camera
  final VoidCallback? onSendFile;

  // Location callbacks (Telegram style)
  final VoidCallback? onSendLocation;             // send current location
  final ValueChanged<Duration>? onSendLiveLocation; // 15m / 1h / 8h
  final VoidCallback? onPickLocationOnMap;

  /// Main accent color.
  final Color accentColor;
  final bool canSendMessages;
  final bool canSendMedia;
  final bool canSendVoice;
  final String? disabledMessage;

  const ConversationInput({
    super.key,
    required this.controller,
    required this.onSend,
    this.onLikePressed,
    this.isRecording = false,
    this.amplitudeStream,
    this.onStartRecording,
    this.onStopAndSendRecording,
    this.onCancelRecording,
    this.onSendImage,
    this.onSendCamera,
    this.onSendVideo,
    this.onSendCameraVideo,
    this.onSendFile,
    this.onSendLocation,
    this.onSendLiveLocation,
    this.onPickLocationOnMap,
    this.accentColor = Colors.pinkAccent,
    this.canSendMessages = true,
    this.canSendMedia = true,
    this.canSendVoice = true,
    this.disabledMessage,
  });

  @override
  State<ConversationInput> createState() => _ConversationInputState();
}

class _ConversationInputState extends State<ConversationInput>
    with SingleTickerProviderStateMixin {
  static const Duration _minDuration = Duration(seconds: 1);

  bool _hasText = false;

  // "#" shortcut detection
  String? _query;    // text after '#', null when no '#' token at the cursor
  int _tokenStart = -1; // index of '#'

  // Recording state
  bool _recording = false;
  final Stopwatch _stopwatch = Stopwatch();
  final ValueNotifier<Duration> _elapsed = ValueNotifier(Duration.zero);
  Timer? _ticker;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  Color _a(Color c, double opacity) => c.withAlpha((opacity * 255).round());

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _hasText = widget.controller.text.trim().isNotEmpty;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);

    _pulseAnimation =
        Tween<double>(begin: 0.3, end: 1.0).animate(_pulseController);
  }

  @override
  void didUpdateWidget(covariant ConversationInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
    if (oldWidget.isRecording && !widget.isRecording && _recording) {
      _resetRecordingState();
    }
  }

  @override
  void dispose() {
    if (_recording) widget.onCancelRecording?.call();
    if (SpeechService().isListening) unawaited(SpeechService().stopListening());
    widget.controller.removeListener(_onTextChanged);
    _ticker?.cancel();
    _elapsed.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  // ───────────────────────── "#" shortcuts ─────────────────────────

  static final RegExp _hashToken = RegExp(r'(?:^|(?<=[\s{(]))#([A-Za-z]*)\d*$');

  void _onTextChanged() {
    final c = widget.controller;
    final hasTextNow = c.text.trim().isNotEmpty;

    String? q;
    var start = -1;

    final sel = c.selection;
    if (sel.isValid && sel.isCollapsed && sel.baseOffset <= c.text.length) {
      final before = c.text.substring(0, sel.baseOffset);
      final m = _hashToken.firstMatch(before);
      if (m != null) {
        q = m[1]!;
        start = before.lastIndexOf('#');
      }
    }

    if (hasTextNow != _hasText || q != _query || start != _tokenStart) {
      setState(() {
        _hasText = hasTextNow;
        _query = q;
        _tokenStart = start;
      });
    }
  }

  void _insertShortcut(ShortcutKey k) {
    final c = widget.controller;
    final end = c.selection.baseOffset;
    if (_tokenStart < 0 || end < _tokenStart) return;
    final t = k.template;
    final newText = c.text.replaceRange(_tokenStart, end, t);
    final closingIndex = _tokenStart + t.indexOf('}');
    final cursorOffset = closingIndex >= 0 ? closingIndex : _tokenStart + t.length;

    c.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursorOffset.clamp(0, newText.length)),
    );
  }

  /// Converts #shortcuts, then calls the parent's onSend.
  void _handleSend() {
    if (SpeechService().isListening) unawaited(SpeechService().stopListening());
    final raw = widget.controller.text;
    final out = MessageShortcuts.apply(raw);
    if (out != raw) widget.controller.text = out;
    widget.onSend();
  }

  Widget _buildShortcutPanel(bool isDark, Color accent) {
    if (_query == null || _recording) {
      return const SizedBox.shrink(key: ValueKey('noPanel'));
    }

    final q = _query!;
    final matches = MessageShortcuts.search(q);
    final exact = q.isEmpty ? null : MessageShortcuts.find(q);

    return TextFieldTapRegion(
      key: const ValueKey('shortcutPanel'),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxHeight: 240),
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        decoration: BoxDecoration(
          color: _a(accent, isDark ? 0.12 : 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.2)),
        ),
        child: matches.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  const Icon(Icons.block_rounded, size: 18, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('#$q is not a shortcut key',
                        style: const TextStyle(color: Colors.red)),
                  ),
                ]),
              )
            : ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          exact != null
                              ? '✓ #${exact.key} is a shortcut key'
                              : 'Shortcut suggestions',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: accent),
                        ),
                        Text(
                          '${matches.length} matches',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final k in matches)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: accent,
                        child: Icon(k.icon, size: 18, color: Colors.white),
                      ),
                      title: Text('#${k.key}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${k.description}\n${k.example}'),
                      isThreeLine: true,
                      trailing: k.key == exact?.key
                          ? Icon(Icons.check_circle_rounded, color: accent)
                          : null,
                      onTap: () => _insertShortcut(k),
                    ),
                ],
              ),
      ),
    );
  }

  // ───────────────────────── Voice recording ─────────────────────────

  Future<void> _beginRecording() async {
    HapticFeedback.mediumImpact();
    _stopwatch..reset()..start();
    _elapsed.value = Duration.zero;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _elapsed.value = _stopwatch.elapsed;
    });
    setState(() => _recording = true);
    try {
      await widget.onStartRecording?.call();
    } catch (_) {
      _resetRecordingState();
    }
  }

  void _resetRecordingState() {
    _ticker?.cancel();
    _stopwatch.stop();
    if (!mounted) return;
    setState(() => _recording = false);
  }

  Future<void> _finishRecording({required bool send}) async {
    if (!_recording) return;
    final elapsed = _stopwatch.elapsed;
    _resetRecordingState();
    if (send && elapsed >= _minDuration) {
      HapticFeedback.lightImpact();
      await widget.onStopAndSendRecording?.call();
    } else {
      if (send && mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text('Recording is too short — record at least 1 second'),
            duration: Duration(seconds: 1),
          ));
      }
      await widget.onCancelRecording?.call();
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // ───────────────────────── Attachments ─────────────────────────

  Future<void> _showSheet(
      BuildContext context, Widget Function(BuildContext) b) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: b,
    );
  }

  void _showAttachmentOptions(BuildContext context) {
    final allItems = <_AttachItem>[
      _AttachItem(Icons.photo_library_rounded, 'Gallery',
          const Color(0xFF2E9CEB), widget.onSendImage),
      _AttachItem(
          Icons.camera_alt_rounded,
          'Camera',
          const Color(0xFFE5483D),
          widget.onSendCamera == null && widget.onSendCameraVideo == null
              ? null
              : () => _showCameraOptions(context)),
      _AttachItem(Icons.videocam_rounded, 'Video', const Color(0xFF8E5BD9),
          widget.onSendVideo),
      if (widget.onSendFile != null)
        _AttachItem(Icons.insert_drive_file_rounded, 'File',
            const Color(0xFFF59E0B), widget.onSendFile),
      _AttachItem(
          Icons.location_on_rounded,
          'Location',
          const Color(0xFF34B35E),
          widget.onSendLocation == null &&
                  widget.onSendLiveLocation == null &&
                  widget.onPickLocationOnMap == null
              ? null
              : () => _showLocationOptions(context)),
    ];
    final items = allItems.where((it) => it.onTap != null).toList();
    if (items.isEmpty) return;

    _showSheet(context, (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: items.length <= 4 ? items.length.clamp(2, 4) : 3,
            mainAxisSpacing: 16,
            childAspectRatio: 0.95,
            children: [
              for (final it in items)
                _buildAttachmentTile(
                  item: it,
                  onTap: () {
                    Navigator.pop(ctx);
                    it.onTap?.call();
                  },
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildAttachmentTile({
    required _AttachItem item,
    required VoidCallback onTap,
  }) {
    final enabled = item.onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: item.color,
              child: Icon(item.icon, color: Colors.white, size: 28),
            ),
            const SizedBox(height: 8),
            Text(item.label,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  void _showCameraOptions(BuildContext context) {
    _showSheet(context, (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Camera',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            if (widget.onSendCamera != null)
              _locationTile(
                icon: Icons.photo_camera_rounded,
                color: const Color(0xFFE5483D),
                title: 'Take photo',
                subtitle: 'Capture a picture with the camera',
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSendCamera?.call();
                },
              ),
            if (widget.onSendCameraVideo != null)
              _locationTile(
                icon: Icons.videocam_rounded,
                color: const Color(0xFF8E5BD9),
                title: 'Record video',
                subtitle: 'Capture a video with the camera',
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSendCameraVideo?.call();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    });
  }

  void _showLocationOptions(BuildContext context) {
    final hasExtras =
        widget.onSendLiveLocation != null || widget.onPickLocationOnMap != null;
    if (!hasExtras) {
      widget.onSendLocation?.call();
      return;
    }
    _showSheet(context, (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onPickLocationOnMap != null)
              _locationTile(
                icon: Icons.map_rounded,
                color: const Color(0xFF2E9CEB),
                title: 'Pick location on map',
                subtitle: 'Search or drop a pin',
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onPickLocationOnMap?.call();
                },
              ),
            if (widget.onSendLocation != null)
              _locationTile(
                icon: Icons.my_location_rounded,
                color: const Color(0xFF34B35E),
                title: 'Send my current location',
                subtitle: 'Share where you are right now',
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSendLocation?.call();
                },
              ),
            if (widget.onSendLiveLocation != null)
              _locationTile(
                icon: Icons.share_location_rounded,
                color: const Color(0xFFE5483D),
                title: 'Share live location',
                subtitle: 'Updates while you move',
                onTap: () {
                  Navigator.pop(ctx);
                  _showLiveDurations(context);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    });
  }

  Widget _locationTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        child: Icon(icon, color: Colors.white),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }

  void _showLiveDurations(BuildContext context) {
    const options = <MapEntry<String, Duration>>[
      MapEntry('for 15 minutes', Duration(minutes: 15)),
      MapEntry('for 1 hour', Duration(hours: 1)),
      MapEntry('for 8 hours', Duration(hours: 8)),
    ];
    _showSheet(context, (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Share live location',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            for (final o in options)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(o.key),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSendLiveLocation?.call(o.value);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    });
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.accentColor;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A161A).withValues(alpha: 0.96)
            : Colors.white.withValues(alpha: 0.96),
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Consumer<ConversationProvider>(
            builder: (context, convo, _) {
              final replyMsg = convo.replyingToMessage;
              if (replyMsg == null) return const SizedBox.shrink();
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(12),
                  border: Border(left: BorderSide(color: accent, width: 4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.reply_rounded, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Replying to @${replyMsg.senderUsername}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: accent,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            replyMsg.previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => convo.clearReplyingToMessage(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              );
            },
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.bottomCenter,
            child: _buildShortcutPanel(isDark, accent),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: !widget.canSendMessages
                  ? Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: _a(accent, isDark ? 0.14 : 0.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                            color: isDark ? Colors.grey[400] : Colors.grey[700],
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.disabledMessage ??
                                  'You do not have permission to send messages.',
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.grey[300]
                                    : Colors.grey[700],
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: _recording
                          ? _buildRecordingBar(accent)
                          : _buildMainRow(isDark, accent),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  void _triggerShortcutMenu() {
    final c = widget.controller;
    final text = c.text;
    final sel = c.selection;
    final offset = sel.isValid ? sel.baseOffset.clamp(0, text.length) : text.length;
    final needsSpace = offset > 0 && !RegExp(r'\s').hasMatch(text[offset - 1]);
    final insert = needsSpace ? ' #' : '#';
    final nextText = text.replaceRange(offset, offset, insert);
    c.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: offset + insert.length),
    );
  }

  Widget _buildMainRow(bool isDark, Color accent) {
    final pillColor =
        isDark ? const Color(0xFF282328) : const Color(0xFFF3F4F7);
    final pillBorder = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.05);

    return Row(
      key: const ValueKey('mainRow'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (widget.canSendMedia) ...[
          Tooltip(
            message: 'Attachments',
            child: Material(
              color: _a(accent, isDark ? 0.18 : 0.11),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _showAttachmentOptions(context),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.add_rounded, color: accent, size: 24),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: pillBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    maxLines: 4,
                    minLines: 1,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(
                      fontSize: 15,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Message...',
                      hintMaxLines: 1,
                      hintStyle: TextStyle(
                        fontSize: 14.5,
                        color:
                            isDark ? Colors.grey.shade500 : Colors.grey.shade500,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                    ),
                    onSubmitted: (_) => _handleSend(),
                  ),
                ),
                if (_query == null) ...[
                  Tooltip(
                    message: 'Shortcuts (#)',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: _triggerShortcutMenu,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 9, 4, 9),
                        child: Text(
                          '#',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _buildDictationMicButton(isDark, accent),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (!_hasText && widget.canSendVoice) ...[
          _buildMicButton(accent),
          const SizedBox(width: 2),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          transitionBuilder: (child, anim) =>
              ScaleTransition(scale: anim, child: child),
          child: _hasText
              ? Material(
                  key: const ValueKey('sendButton'),
                  color: accent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _handleSend,
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                )
              : Material(
                  key: const ValueKey('likeButton'),
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onLikePressed,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.thumb_up_rounded,
                        color: accent,
                        size: 22,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildDictationMicButton(bool isDark, Color accent) {
    return ListenableBuilder(
      listenable: SpeechService(),
      builder: (context, _) {
        final speech = SpeechService();
        final isListening = speech.isListening;
        final isKhmer = speech.currentLocaleId.startsWith('km');

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isListening)
              Container(
                margin: const EdgeInsets.only(right: 2),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 7,
                      height: 7,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 3),
                    InkWell(
                      onTap: () {
                        final nextLocale = isKhmer ? 'en_US' : 'km_KH';
                        speech.setLocale(nextLocale);
                      },
                      child: Text(
                        isKhmer ? 'KM' : 'EN',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Tooltip(
              message: isListening
                  ? 'Stop dictation'
                  : 'Dictate message (${isKhmer ? "Khmer" : "English"})',
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () async {
                  if (isListening) {
                    await speech.stopListening();
                  } else {
                    await speech.startListening(
                      controller: widget.controller,
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 9, 8, 9),
                  child: isListening
                      ? AnimatedBuilder(
                          animation: _pulseAnimation,
                          builder: (context, child) => Transform.scale(
                            scale: 0.9 + (_pulseAnimation.value * 0.2),
                            child: Icon(
                              Icons.mic_rounded,
                              size: 19,
                              color: accent,
                            ),
                          ),
                        )
                      : Icon(
                          Icons.mic_none_rounded,
                          size: 19,
                          color: isDark
                              ? Colors.grey.shade400
                              : Colors.grey.shade600,
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRecordingBar(Color accent) {
    return Container(
      key: const ValueKey('recordingBar'),
      height: 48,
      padding: const EdgeInsets.only(left: 4, right: 4),
      decoration: BoxDecoration(
        color: _a(accent, 0.08),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
            tooltip: 'Cancel',
            onPressed: () {
              HapticFeedback.mediumImpact();
              _finishRecording(send: false);
            },
          ),
          FadeTransition(
            opacity: _pulseAnimation,
            child: const Icon(Icons.fiber_manual_record,
                color: Colors.red, size: 12),
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<Duration>(
            valueListenable: _elapsed,
            builder: (_, d, __) => Text(
              _fmt(d),
              style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _LiveWaveform(
              color: accent,
              amplitude: widget.amplitudeStream,
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: accent,
            shape: const CircleBorder(),
            child: Tooltip(
              message: 'Stop & send',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _finishRecording(send: true),
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(Icons.send_rounded, color: Colors.white, size: 20),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMicButton(Color accent) {
    return Tooltip(
      message: 'Tap to record voice',
      child: GestureDetector(
        key: const ValueKey('mic'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_recording) {
            _finishRecording(send: true);
          } else {
            _beginRecording();
          }
        },
        child: AnimatedScale(
          duration: const Duration(milliseconds: 120),
          scale: _recording ? 1.2 : 1.0,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _recording ? accent : Colors.transparent,
            ),
            child: Icon(
              _recording ? Icons.stop_rounded : Icons.mic,
              size: _recording ? 24 : 26,
              color: _recording ? Colors.white : accent,
            ),
          ),
        ),
      ),
    );
  }
}

class _AttachItem {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  const _AttachItem(this.icon, this.label, this.color, this.onTap);
}

// ───────────────────────── Live waveform ─────────────────────────

class _LiveWaveform extends StatefulWidget {
  final Color color;
  final Stream<double>? amplitude;
  const _LiveWaveform({required this.color, this.amplitude});

  @override
  State<_LiveWaveform> createState() => _LiveWaveformState();
}

class _LiveWaveformState extends State<_LiveWaveform> {
  static const int _maxBars = 40;
  final List<double> _bars = List.filled(_maxBars, 0.05, growable: true);
  final Random _rnd = Random();
  StreamSubscription<double>? _sub;
  Timer? _fake;

  @override
  void initState() {
    super.initState();
    if (widget.amplitude != null) {
      _sub = widget.amplitude!.listen(_push);
    } else {
      _fake = Timer.periodic(const Duration(milliseconds: 90),
          (_) => _push(0.15 + _rnd.nextDouble() * 0.85));
    }
  }

  void _push(double v) {
    if (!mounted) return;
    setState(() {
      _bars.removeAt(0);
      _bars.add(v.clamp(0.05, 1.0));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _fake?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: CustomPaint(
        size: Size.infinite,
        painter: _WavePainter(List.of(_bars), widget.color),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<double> bars;
  final Color color;
  _WavePainter(this.bars, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final step = size.width / bars.length;
    final midY = size.height / 2;
    for (var i = 0; i < bars.length; i++) {
      final h = max(3.0, bars[i] * size.height);
      final x = step * i + step / 2;
      canvas.drawLine(Offset(x, midY - h / 2), Offset(x, midY + h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => true;
}
