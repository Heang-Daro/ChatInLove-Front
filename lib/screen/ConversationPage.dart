import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import '../service/ChatAppearanceService.dart';
import '../service/DeviceLocationService.dart';
import '../service/web_file_picker.dart';
import '../util/ConversationBackgroundTemplates.dart';
import '../util/conversation_permission_policy.dart';
import 'message/ConversationBody.dart';
import 'message/ConversationHeader.dart';
import 'message/ConversationInput.dart';
import 'message/LocationMessageWidgets.dart';
import 'message/message_shortcuts.dart';

class ConversationPage extends StatefulWidget {
  final String conversationId;
  final String chatName;
  final IconData avatar;
  final bool isGroup;

  const ConversationPage({
    super.key,
    required this.conversationId,
    required this.chatName,
    required this.avatar,
    this.isGroup = false,
  });

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage>
    with WidgetsBindingObserver {
  static const MethodChannel _filePickerChannel = MethodChannel(
    'com.example.love_in_chat/file_picker',
  );

  ConversationProvider? _convoProvider;
  AuthProvider? _authProvider;

  // Use ShortcutTextController so valid #keys are highlighted while typing.
  final ShortcutTextController _messageController = ShortcutTextController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();

  bool _isRecording = false;
  DateTime? _lastTypingEventTime;

  // Live amplitude stream for the waveform in the input bar.
  StreamController<double>? _amplitudeController;
  Timer? _amplitudeTicker;

  // ── #loop macro state ─────────────────────────────────────────────────────
  bool _loopRunning   = false;
  bool _loopCancelled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messageController.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final convos = context.read<ConversationProvider>();
      _authProvider = auth;
      _convoProvider = convos;
      convos.fetchConversationById(auth, widget.conversationId);
      convos.fetchMessages(auth, widget.conversationId);
      convos.fetchActiveLiveLocations(auth, widget.conversationId);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _convoProvider ??= context.read<ConversationProvider>();
    _authProvider ??= context.read<AuthProvider>();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final auth = _authProvider;
      final convos = _convoProvider;
      if (auth != null && convos != null) {
        convos.fetchMessages(auth, widget.conversationId);
      }
    }
  }

  void _onScroll() {
    // When scrolling near the top of the reverse ListView (which is maxScrollExtent)
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      final auth = context.read<AuthProvider>();
      context.read<ConversationProvider>().loadMoreMessages(auth, widget.conversationId);
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0, // In reverse list, 0.0 is the latest message!
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onTextChanged() {
    final conversations = context.read<ConversationProvider>();
    if (_messageController.text.isEmpty) {
      conversations.sendTyping(widget.conversationId, isTyping: false);
      return;
    }
    final now = DateTime.now();
    if (_lastTypingEventTime == null ||
        now.difference(_lastTypingEventTime!) > const Duration(seconds: 2)) {
      _lastTypingEventTime = now;
      conversations.sendTyping(widget.conversationId, isTyping: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _convoProvider?.leaveActiveConversation(widget.conversationId);
    _messageController.removeListener(_onTextChanged);
    _messageController.dispose();
    _scrollController.dispose();
    _audioRecorder.dispose();
    _amplitudeTicker?.cancel();
    _amplitudeController?.close();
    super.dispose();
  }

  // ── Send message — full if/else chain ─────────────────────────────────────
  Future<void> _sendMessage() async {
    final raw = _messageController.text.trim();
    if (raw.isEmpty) return;

    // ── Branch 1: #loop macro ─────────────────────────────────────────────
    final loopMatch = RegExp(
      r'^#loop\s+(?:(\d+)\s+)?(.+)$',
      caseSensitive: false,
    ).firstMatch(raw);

    if (loopMatch != null) {
      _messageController.clear();

      if (_loopRunning) {
        // A loop is already running — cancel it instead of starting a new one.
        _loopCancelled = true;
        return;
      }

      final requestedCount = int.tryParse(loopMatch.group(1) ?? '') ?? 100;
      final count   = requestedCount.clamp(1, 100);
      // Apply any nested #shortcuts inside the loop message before repeating.
      final message = MessageShortcuts.apply(loopMatch.group(2)!.trim());

      if (message.isEmpty) return;

      _loopRunning   = true;
      _loopCancelled = false;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: StatefulBuilder(
            builder: (ctx, _) => Row(children: [
              Expanded(
                child: Text('Sending "$message" × $count…',
                    overflow: TextOverflow.ellipsis),
              ),
              TextButton(
                onPressed: () {
                  _loopCancelled = true;
                  ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
                },
                child: const Text('Cancel', style: TextStyle(color: Colors.white)),
              ),
            ]),
          ),
          duration: Duration(seconds: count * 2),
          backgroundColor: Colors.pinkAccent,
        ));
      }

      _runLoop(message, count);

    // ── Branch 2: other #shortcuts (bold, italic, code, upper, lower …) ──
    } else if (raw.contains('#') && MessageShortcuts.apply(raw) != raw) {
      // The text contains at least one valid #key{} shortcut.
      final converted = MessageShortcuts.apply(raw);
      _messageController.clear();
      _scrollToBottom();
      context.read<ConversationProvider>().sendTyping(widget.conversationId, isTyping: false);
      await context.read<ConversationProvider>().sendMessage(
        context.read<AuthProvider>(),
        widget.conversationId,
        converted,
      );

    // ── Branch 3: plain text (most common path) ───────────────────────────
    } else {
      _messageController.clear();
      _scrollToBottom();
      context.read<ConversationProvider>().sendTyping(widget.conversationId, isTyping: false);
      await context.read<ConversationProvider>().sendMessage(
        context.read<AuthProvider>(),
        widget.conversationId,
        raw,
      );
    }
  }

  // ── Loop runner ───────────────────────────────────────────────────────────
  Future<void> _runLoop(String message, int count) async {
    final auth   = context.read<AuthProvider>();
    final convos = context.read<ConversationProvider>();
    int sent = 0;

    for (var i = 0; i < count; i++) {
      if (_loopCancelled || !mounted) break;
      await convos.sendMessage(auth, widget.conversationId, message);
      sent++;
      await Future.delayed(const Duration(milliseconds: 150));
    }

    if (!mounted) return;
    _loopRunning   = false;
    _loopCancelled = false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Sent "$message" $sent time${sent == 1 ? '' : 's'}.'),
        duration: const Duration(seconds: 3),
        backgroundColor: Colors.pinkAccent,
      ));
  }

  // ── Like button ───────────────────────────────────────────────────────────
  Future<void> _sendLike() => context.read<ConversationProvider>().sendMessage(
        context.read<AuthProvider>(),
        widget.conversationId,
        '👍',
      );

  // ── Media helpers ─────────────────────────────────────────────────────────
  Future<void> _pickMedia({
    required ImageSource source,
    required MessageType type,
  }) async {
    final file = type == MessageType.IMAGE
        ? await _picker.pickImage(source: source)
        : await _picker.pickVideo(source: source);
    if (file == null) return;

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          type == MessageType.IMAGE
              ? 'Encrypting & uploading image…'
              : 'Compressing, encrypting & uploading video…',
        ),
      ),
    );

    final provider = context.read<ConversationProvider>();
    final auth = context.read<AuthProvider>();
    bool success;
    if (kIsWeb) {
      final bytes = await file.readAsBytes();
      success = await provider.uploadAndSendEncryptedMediaBytes(
        auth,
        widget.conversationId,
        bytes,
        file.name,
        mediaType: type,
      );
    } else {
      success = await provider.uploadAndSendEncryptedMedia(
        auth,
        widget.conversationId,
        File(file.path),
        mediaType: type,
      );
    }

    if (!mounted || success) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to upload ${type == MessageType.IMAGE ? 'image' : 'video'}.',
        ),
      ),
    );
  }

  // ── File attachment helper ────────────────────────────────────────────────
  Future<String?> _showRenameFileDialog(
    BuildContext context,
    String originalFileName,
  ) async {
    final lastDotIndex = originalFileName.lastIndexOf('.');
    final String baseName;
    final String extension;
    if (lastDotIndex > 0 && lastDotIndex < originalFileName.length - 1) {
      baseName = originalFileName.substring(0, lastDotIndex);
      extension = originalFileName.substring(lastDotIndex);
    } else {
      baseName = originalFileName;
      extension = '';
    }

    final controller = TextEditingController(text: baseName);
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: baseName.length,
    );

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final lang = ctx.read<LanguageProvider>();
        String? errorText;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            void validateAndSubmit() {
              final input = controller.text.trim();
              if (input.isEmpty) {
                setDialogState(() {
                  errorText = lang.tr('file_name_empty');
                });
                return;
              }
              if (RegExp(r'[/:\\*?"<>|\x00-\x1F]').hasMatch(input) ||
                  input == '.' ||
                  input == '..') {
                setDialogState(() {
                  errorText = lang.tr('file_name_invalid');
                });
                return;
              }

              final String finalName;
              if (extension.isNotEmpty &&
                  !input.toLowerCase().endsWith(extension.toLowerCase())) {
                finalName = '$input$extension';
              } else {
                finalName = input;
              }

              Navigator.of(ctx).pop(finalName);
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: Row(
                children: [
                  const Icon(Icons.edit_note_rounded, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 10),
                  Text(
                    lang.tr('rename_file'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: lang.tr('file_name'),
                      suffixText: extension.isNotEmpty ? extension : null,
                      suffixStyle: TextStyle(
                        color: Theme.of(context).hintColor,
                        fontWeight: FontWeight.bold,
                      ),
                      errorText: errorText,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() {
                          errorText = null;
                        });
                      }
                    },
                    onSubmitted: (_) => validateAndSubmit(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(null),
                  child: Text(lang.tr('cancel')),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                  ),
                  onPressed: validateAndSubmit,
                  child: Text(lang.tr('send')),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
    return result;
  }

  Future<void> _pickAndSendFile() async {
    if (kIsWeb) {
      try {
        final picked = await pickWebFile();
        if (picked == null || !mounted) return;
        if (picked.bytes.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selected file is empty.'),
              backgroundColor: Colors.redAccent,
            ),
          );
          return;
        }

        final newName = await _showRenameFileDialog(context, picked.name);
        if (newName == null || newName.isEmpty || !mounted) return;

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Uploading $newName…')));

        final success = await context
            .read<ConversationProvider>()
            .uploadAndSendMessage(
              context.read<AuthProvider>(),
              widget.conversationId,
              picked.bytes,
              newName,
              overrideType: MessageType.FILE,
            );

        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        if (!success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to upload $newName.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not pick file.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    if (!Platform.isAndroid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File picking is currently supported on Android and Web/PWA.'),
        ),
      );
      return;
    }

    try {
      final result = await _filePickerChannel.invokeMapMethod<String, dynamic>(
        'pickFile',
      );
      final path = result?['path']?.toString();
      final name = result?['name']?.toString() ?? 'file';
      if (path == null || path.isEmpty || !mounted) return;

      final newName = await _showRenameFileDialog(context, name);
      if (newName == null || newName.isEmpty || !mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Uploading $newName…')));

      final success = await context
          .read<ConversationProvider>()
          .uploadResumableMedia(
            context.read<AuthProvider>(),
            widget.conversationId,
            File(path),
            overrideType: MessageType.FILE,
            customFileName: newName,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to upload $newName.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not pick file.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // ── Location helpers ──────────────────────────────────────────────────────
  Future<void> _sendCurrentLocation({bool allowPrompt = true}) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Getting your current location...'),
          duration: Duration(seconds: 2),
        ),
      );

    final outcome = await DeviceLocationService.requestLocationWithStatus(
      askPermission: true,
    );
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    final loc = outcome.location;
    if (loc == null || !loc.hasPosition) {
      if (allowPrompt && outcome.failureReason != null) {
        final retry = await promptEnableLocationIfNeeded(
          context,
          outcome.failureReason!,
        );
        if (retry &&
            mounted &&
            (kIsWeb ||
                outcome.failureReason == LocationFailureReason.permissionDenied)) {
          await _sendCurrentLocation(allowPrompt: false);
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not access location. Please enable GPS and location permission.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final parts = [
      loc.city,
      loc.country,
    ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();
    final label = parts.isNotEmpty ? parts.join(', ') : 'Current Location';
    final text = LocationMessageData.format(
      latitude: loc.mapX!,
      longitude: loc.mapY!,
      label: label,
    );

    final sent = await context.read<ConversationProvider>().sendMessage(
      context.read<AuthProvider>(),
      widget.conversationId,
      text,
    );
    if (!mounted || sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Failed to send location.'),
        backgroundColor: Colors.redAccent,
      ),
    );
  }

  Future<void> _pickLocationOnMap() async {
    final picked = await Navigator.push<LocationMessageData>(
      context,
      MaterialPageRoute(builder: (_) => const LocationPickerPage()),
    );
    if (picked == null || !mounted) return;

    final text = LocationMessageData.format(
      latitude: picked.latitude,
      longitude: picked.longitude,
      label: picked.label,
    );
    final sent = await context.read<ConversationProvider>().sendMessage(
      context.read<AuthProvider>(),
      widget.conversationId,
      text,
    );
    if (!mounted || sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Failed to send location.'),
        backgroundColor: Colors.redAccent,
      ),
    );
  }

  Future<void> _startLiveLocation(
    Duration duration, {
    bool allowPrompt = true,
  }) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Starting live location...'),
          duration: Duration(seconds: 2),
        ),
      );

    final outcome = await DeviceLocationService.requestLocationWithStatus(
      askPermission: true,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    final loc = outcome.location;
    if (loc == null || !loc.hasPosition) {
      if (allowPrompt && outcome.failureReason != null) {
        final retry = await promptEnableLocationIfNeeded(
          context,
          outcome.failureReason!,
        );
        if (retry &&
            mounted &&
            (kIsWeb ||
                outcome.failureReason == LocationFailureReason.permissionDenied)) {
          await _startLiveLocation(duration, allowPrompt: false);
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not access location. Please enable GPS and location permission.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final parts = [
      loc.city,
      loc.country,
    ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();
    final label = parts.isNotEmpty ? parts.join(', ') : 'Live Location';

    final session = await context
        .read<ConversationProvider>()
        .startLiveLocation(
          context.read<AuthProvider>(),
          widget.conversationId,
          latitude: loc.mapX!,
          longitude: loc.mapY!,
          durationSeconds: duration.inSeconds,
          label: label,
          chatTitle: widget.chatName,
        );

    if (!mounted) return;
    if (session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to start live location.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final mins = duration.inMinutes;
    final durText = mins >= 60 ? '${duration.inHours}h' : '${mins}m';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Sharing live location for $durText'),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  // ── Voice recording ───────────────────────────────────────────────────────
  Future<void> _startRecording() async {
    if (!await _audioRecorder.hasPermission()) return;

    String? path;
    if (!kIsWeb) {
      final dir = await getTemporaryDirectory();
      path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    }
    await _audioRecorder.start(const RecordConfig(), path: path ?? '');

    // Stream amplitude values for the live waveform.
    _amplitudeController = StreamController<double>.broadcast();
    _amplitudeTicker = Timer.periodic(const Duration(milliseconds: 100), (_) async {
      try {
        final amp = await _audioRecorder.getAmplitude();
        if (!(_amplitudeController?.isClosed ?? true)) {
          // Normalize dBFS (-160…0) → 0…1
          final norm = ((amp.current + 160) / 160).clamp(0.0, 1.0);
          _amplitudeController?.add(norm);
        }
      } catch (_) {}
    });

    if (mounted) setState(() => _isRecording = true);
  }

  Future<void> _stopAndSendRecording() async {
    _amplitudeTicker?.cancel();
    _amplitudeController?.close();
    _amplitudeController = null;

    final path = await _audioRecorder.stop();
    if (mounted) setState(() => _isRecording = false);
    if (path == null) return;

    final Uint8List bytes;
    if (kIsWeb) {
      final response = await http.get(Uri.parse(path));
      bytes = response.bodyBytes;
    } else {
      bytes = await File(path).readAsBytes();
    }

    if (!mounted) return;
    final success = await context.read<ConversationProvider>().uploadAndSendMessage(
          context.read<AuthProvider>(),
          widget.conversationId,
          bytes,
          'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
          overrideType: MessageType.VOICE,
        );
    if (!mounted || success) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Failed to upload voice message.')),
    );
  }

  Future<void> _cancelRecording() async {
    _amplitudeTicker?.cancel();
    _amplitudeController?.close();
    _amplitudeController = null;
    await _audioRecorder.stop();
    if (mounted) setState(() => _isRecording = false);
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final convoProvider = context.watch<ConversationProvider>();
    final currentUserId =
        context.read<AuthProvider>().currentUserId?.trim() ?? '';
    final conversation = convoProvider.findConversation(widget.conversationId);
    final effectivePerms = ConversationPermissionPolicy.resolve(
      conversation,
      currentUserId: currentUserId,
    );

    return ValueListenableBuilder<Color>(
      valueListenable: ChatAppearanceService.backgroundColor,
      builder: (context, backgroundColor, _) {
        return Scaffold(
          backgroundColor: backgroundColor,
          appBar: ConversationHeader(
            conversationId: widget.conversationId,
            chatName: widget.chatName,
            avatar: widget.avatar,
            isGroup: widget.isGroup,
          ),
          body: ConversationBackgroundView(
            template: conversation?.backgroundTemplate,
            fallbackColor: backgroundColor,
            isDark: isDark,
            child: Column(
              children: [
                ActiveLiveLocationBanner(conversationId: widget.conversationId),
                ConversationBody(scrollController: _scrollController),
                ConversationInput(
                  controller: _messageController,
                  onSend: _sendMessage,
                  onLikePressed: _sendLike,
                  isRecording: _isRecording,
                  amplitudeStream: _amplitudeController?.stream,
                  onStartRecording: _startRecording,
                  onStopAndSendRecording: _stopAndSendRecording,
                  onCancelRecording: _cancelRecording,
                  onSendImage: () => _pickMedia(
                      source: ImageSource.gallery, type: MessageType.IMAGE),
                  onSendCamera: () => _pickMedia(
                      source: ImageSource.camera, type: MessageType.IMAGE),
                  onSendVideo: () => _pickMedia(
                      source: ImageSource.gallery, type: MessageType.VIDEO),
                  onSendCameraVideo: () => _pickMedia(
                      source: ImageSource.camera, type: MessageType.VIDEO),
                  onSendFile: _pickAndSendFile,
                  onSendLocation: _sendCurrentLocation,
                  onSendLiveLocation: _startLiveLocation,
                  onPickLocationOnMap: _pickLocationOnMap,
                  canSendMessages: effectivePerms.canSendMessages,
                  canSendMedia: effectivePerms.canSendFiles,
                  canSendVoice: effectivePerms.canSendVoice,
                  disabledMessage: effectivePerms.disabledMessage,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
