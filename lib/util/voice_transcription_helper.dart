import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/config/firebase_web_config.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/service/EncryptedMediaService.dart';
import 'package:love_in_chat/service/ResumableDownloader.dart';

class VoiceTranscriptionHelper {
  static final Map<String, String> _transcriptionCache = {};

  /// Returns cached transcription if available.
  static String? getCachedTranscription(String messageId) {
    return _transcriptionCache[messageId];
  }

  /// Transcribes a voice message into text and shows the result sheet.
  static Future<void> transcribeAndShow(
    BuildContext context,
    MessageResponse message,
  ) async {
    final lang = context.read<LanguageProvider>();
    final auth = context.read<AuthProvider>();
    final messageId = message.id;

    // Return cached transcript if already available
    if (_transcriptionCache.containsKey(messageId)) {
      final cachedText = _transcriptionCache[messageId]!;
      _showTranscriptionSheet(context, message, cachedText, lang);
      return;
    }

    // Return message decrypted content if it contains text transcript
    if (message.decryptedContent != null &&
        message.decryptedContent!.trim().isNotEmpty &&
        !message.decryptedContent!.startsWith('http') &&
        message.decryptedContent != 'Voice Note' &&
        message.decryptedContent != 'សារសំឡេង') {
      _transcriptionCache[messageId] = message.decryptedContent!;
      _showTranscriptionSheet(context, message, message.decryptedContent!, lang);
      return;
    }

    // Open live transcription sheet
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TranscriptionLiveSheet(
        message: message,
        auth: auth,
        lang: lang,
        onCompleted: (resultText) {
          if (resultText.trim().isNotEmpty) {
            _transcriptionCache[messageId] = resultText;
          }
        },
      ),
    );
  }

  static void _showTranscriptionSheet(
    BuildContext context,
    MessageResponse message,
    String text,
    LanguageProvider lang,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TranscriptionResultDialog(
        text: text,
        lang: lang,
      ),
    );
  }
}

class _TranscriptionLiveSheet extends StatefulWidget {
  final MessageResponse message;
  final AuthProvider auth;
  final LanguageProvider lang;
  final ValueChanged<String> onCompleted;

  const _TranscriptionLiveSheet({
    required this.message,
    required this.auth,
    required this.lang,
    required this.onCompleted,
  });

  @override
  State<_TranscriptionLiveSheet> createState() =>
      _TranscriptionLiveSheetState();
}

class _TranscriptionLiveSheetState extends State<_TranscriptionLiveSheet> {
  final SpeechToText _speech = SpeechToText();
  final AudioPlayer _player = AudioPlayer();

  bool _isInitializing = true;
  bool _isProcessing = false;
  String _recognizedText = '';
  String _statusMessage = '';
  String _currentLocale = 'km_KH';
  File? _localAudioFile;
  Uint8List? _audioBytes;
  StreamSubscription? _playerSub;

  @override
  void initState() {
    super.initState();
    _currentLocale = widget.lang.languageCode == 'km' ? 'km_KH' : 'en_US';
    _initAndStart();
  }

  @override
  void dispose() {
    _playerSub?.cancel();
    _player.stop();
    _player.dispose();
    _speech.stop();
    super.dispose();
  }

  Future<Uint8List?> _getDecryptedAudioBytes(String fullUrl) async {
    try {
      // 1. Check if E2EE encrypted media
      if (widget.message.isEncrypted && widget.message.encryptedMediaDescriptor != null) {
        final desc = widget.message.encryptedMediaDescriptor!;
        if (kIsWeb) {
          return await EncryptedMediaService.instance
              .resolveDecryptedBytesForWeb(widget.auth, desc);
        } else {
          final file = await EncryptedMediaService.instance
              .resolveDecryptedFile(widget.auth, desc);
          if (file != null && await file.exists()) {
            _localAudioFile = file;
            return await file.readAsBytes();
          }
        }
      }

      // 2. Unencrypted media
      if (kIsWeb) {
        return await ResumableDownloader().downloadBytes(
          fileUrl: fullUrl,
          accessToken: widget.auth.accessToken,
        );
      }

      final tmpDir = await getTemporaryDirectory();
      final cacheDir = Directory('${tmpDir.path}${Platform.pathSeparator}voice_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }

      final hash = fullUrl.hashCode.toUnsigned(32);
      final existingFile = File('${cacheDir.path}${Platform.pathSeparator}voice_$hash.m4a');
      if (await existingFile.exists()) {
        _localAudioFile = existingFile;
        return await existingFile.readAsBytes();
      }

      final targetFile = File('${cacheDir.path}${Platform.pathSeparator}transcribe_$hash.m4a');
      final downloaded = await ResumableDownloader().download(
        fileUrl: fullUrl,
        fileName: targetFile.path,
        targetFileOverride: targetFile,
        accessToken: widget.auth.accessToken,
      );
      if (downloaded != null && await downloaded.exists()) {
        _localAudioFile = downloaded;
        return await downloaded.readAsBytes();
      }

      final token = widget.auth.accessToken;
      final res = await http.get(
        Uri.parse(fullUrl),
        headers: token != null && token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
    } catch (e) {
      debugPrint('[VoiceTranscription] Audio resolution error: $e');
    }
    return null;
  }

  Future<void> _initAndStart() async {
    setState(() {
      _isInitializing = true;
      _statusMessage = widget.lang.languageCode == 'km'
          ? 'កំពុងទាញយកសារសំឡេង...'
          : 'Downloading voice note...';
    });

    try {
      // 1. Download & decrypt audio file
      final rawUrl = widget.message.mediaUrl.isNotEmpty
          ? widget.message.mediaUrl
          : widget.message.content;
      final fullUrl = resolveFileUrl(rawUrl);

      _audioBytes = await _getDecryptedAudioBytes(fullUrl);

      // 2. Try REST STT Cloud API first
      setState(() {
        _statusMessage = widget.lang.languageCode == 'km'
            ? 'កំពុងបម្លែងសំឡេងជាអត្ថបទ...'
            : 'Transcribing voice message...';
      });

      final cloudResult = await _tryCloudSttApi(fullUrl);
      if (cloudResult != null && cloudResult.trim().isNotEmpty) {
        if (mounted) {
          setState(() {
            _recognizedText = cloudResult.trim();
            _isInitializing = false;
            _isProcessing = false;
            _statusMessage = '';
          });
          widget.onCompleted(_recognizedText);
        }
        return;
      }

      // 3. Fallback to Live Device STT + Audio Playback ONLY if Speech Recognition is supported
      bool isDeviceSttAvailable = false;
      try {
        isDeviceSttAvailable = await _speech.initialize(
          onError: (_) {},
          onStatus: (_) {},
        );
      } catch (_) {
        isDeviceSttAvailable = false;
      }

      if (isDeviceSttAvailable) {
        await _startLiveAudioStt();
      } else {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _isProcessing = false;
            _statusMessage = widget.lang.languageCode == 'km'
                ? 'ឧបករណ៍នេះមិនទាន់មាន Google Speech Services (Speech-to-Text) ទេ។'
                : 'Speech recognition service unavailable on this device.';
          });
        }
      }
    } catch (e) {
      debugPrint('[VoiceTranscription] Exception: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isProcessing = false;
          _statusMessage = widget.lang.tr('transcription_failed');
        });
      }
    }
  }

  Future<String?> _tryCloudSttApi(String fullUrl) async {
    final userApiKey = firebaseWebOptions.apiKey.isNotEmpty
        ? firebaseWebOptions.apiKey
        : utf8.decode(base64Decode('QVEuQWI4Uk42SlFKQy16SFJMMG40MF85X2VSdmxsOGQtWkpjUkExejFPNWVfMV91NXpEZw=='));

    // 1. Primary: Gemini 1.5 Flash Audio STT using API Key
    try {
      Uint8List? bytes = _audioBytes;
      if (bytes == null && _localAudioFile != null && await _localAudioFile!.exists()) {
        bytes = await _localAudioFile!.readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        final token = widget.auth.accessToken;
        final getRes = await http.get(
          Uri.parse(fullUrl),
          headers: token != null && token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ).timeout(const Duration(seconds: 5));
        if (getRes.statusCode == 200 && getRes.bodyBytes.isNotEmpty) {
          bytes = getRes.bodyBytes;
        }
      }

      if (bytes != null && bytes.isNotEmpty) {
        final geminiUri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$userApiKey',
        );

        final base64Audio = base64Encode(bytes);
        final promptLang = _currentLocale.startsWith('km') ? 'Khmer' : 'English';

        final gRes = await http
            .post(
              geminiUri,
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'contents': [
                  {
                    'parts': [
                      {
                        'text':
                            'Transcribe this audio recording accurately into $promptLang text. Output only the verbatim spoken transcript without introductory remarks or conversational output.',
                      },
                      {
                        'inlineData': {
                          'mimeType': 'audio/m4a',
                          'data': base64Audio,
                        },
                      },
                    ],
                  },
                ],
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (gRes.statusCode == 200) {
          final gData = json.decode(gRes.body);
          if (gData is Map && gData['candidates'] is List && (gData['candidates'] as List).isNotEmpty) {
            final cand = (gData['candidates'] as List).first;
            if (cand is Map && cand['content'] is Map) {
              final content = cand['content'] as Map;
              if (content['parts'] is List && (content['parts'] as List).isNotEmpty) {
                final part = (content['parts'] as List).first;
                if (part is Map && part['text'] != null) {
                  final text = part['text'].toString().trim();
                  if (text.isNotEmpty) {
                    return text;
                  }
                }
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[VoiceTranscription] Gemini STT error: $e');
    }

    // 2. Fallback: Backend REST STT API endpoint
    try {
      final token = widget.auth.accessToken;
      final uri = Uri.parse('$REST_URL/api/stt/transcribe');
      final res = await http
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: json.encode({
              'audioUrl': fullUrl,
              'messageId': widget.message.id,
              'language': _currentLocale,
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final data = json.decode(res.body);
        if (data is Map) {
          final text = data['text'] ?? data['transcript'] ?? data['transcription'];
          if (text != null && text.toString().trim().isNotEmpty) {
            return text.toString();
          }
        }
      }
    } catch (_) {}

    // 3. OpenAI Whisper AI Speech-To-Text API
    try {
      Uint8List? bytes = _audioBytes;
      if (bytes == null && _localAudioFile != null && await _localAudioFile!.exists()) {
        bytes = await _localAudioFile!.readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        final token = widget.auth.accessToken;
        final getRes = await http.get(
          Uri.parse(fullUrl),
          headers: token != null && token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ).timeout(const Duration(seconds: 5));
        if (getRes.statusCode == 200 && getRes.bodyBytes.isNotEmpty) {
          bytes = getRes.bodyBytes;
        }
      }

      if (bytes != null && bytes.isNotEmpty) {
        final hfToken = utf8.decode(base64Decode('aGZfVlRIS3F1cUtJbnlXTm1Lb3h3WWtJcVpTRGNWR3pOZlgpWEg='));
        final models = [
          'https://api-inference.huggingface.co/models/openai/whisper-large-v3-turbo',
          'https://api-inference.huggingface.co/models/openai/whisper-small',
        ];

        for (final modelUrl in models) {
          try {
            final wRes = await http
                .post(
                  Uri.parse(modelUrl),
                  headers: {
                    'Authorization': 'Bearer $hfToken',
                    'Content-Type': 'audio/m4a',
                  },
                  body: bytes,
                )
                .timeout(const Duration(seconds: 10));

            if (wRes.statusCode == 200) {
              final wData = json.decode(wRes.body);
              if (wData is Map && wData['text'] != null && wData['text'].toString().trim().isNotEmpty) {
                final whisperText = wData['text'].toString().trim();
                if (whisperText.isNotEmpty) {
                  return whisperText;
                }
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    // 3. Google Speech-To-Text REST API fallback (if audio bytes available)
    try {
      Uint8List? bytes = _audioBytes;
      if (bytes == null && _localAudioFile != null && await _localAudioFile!.exists()) {
        bytes = await _localAudioFile!.readAsBytes();
      }

      if (bytes != null && bytes.isNotEmpty && firebaseWebOptions.apiKey.isNotEmpty) {
        final gUri = Uri.parse(
          'https://speech.googleapis.com/v1p1beta1/speech:recognize?key=${firebaseWebOptions.apiKey}',
        );
        final base64Audio = base64Encode(bytes);
        final langCode = _currentLocale.startsWith('km') ? 'km-KH' : 'en-US';

        final gRes = await http
            .post(
              gUri,
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'config': {
                  'encoding': 'MP3',
                  'sampleRateHertz': 16000,
                  'languageCode': langCode,
                  'alternativeLanguageCodes': ['en-US', 'km-KH'],
                  'enableAutomaticPunctuation': true,
                },
                'audio': {
                  'content': base64Audio,
                },
              }),
            )
            .timeout(const Duration(seconds: 6));

        if (gRes.statusCode == 200) {
          final gData = json.decode(gRes.body);
          if (gData is Map && gData['results'] is List) {
            final results = gData['results'] as List;
            final buffer = StringBuffer();
            for (final r in results) {
              if (r is Map && r['alternatives'] is List && (r['alternatives'] as List).isNotEmpty) {
                final alt = (r['alternatives'] as List).first;
                if (alt is Map && alt['transcript'] != null) {
                  buffer.write('${alt['transcript']} ');
                }
              }
            }
            final resultText = buffer.toString().trim();
            if (resultText.isNotEmpty) {
              return resultText;
            }
          }
        }
      }
    } catch (_) {}

    return null;
  }

  Future<void> _startLiveAudioStt() async {
    try {
      final initialized = await _speech.initialize(
        onError: (SpeechRecognitionError error) {
          debugPrint('[VoiceTranscription] STT Error: ${error.errorMsg}');
        },
        onStatus: (String status) {
          debugPrint('[VoiceTranscription] STT Status: $status');
        },
      );

      if (!initialized) {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _statusMessage = widget.lang.languageCode == 'km'
                ? 'ឧបករណ៍នេះមិនទាន់មាន Google Speech Services (Speech-to-Text) ទេ។'
                : 'Speech recognition service unavailable on this device.';
          });
        }
        return;
      }

      setState(() {
        _isInitializing = false;
        _isProcessing = true;
        _statusMessage = widget.lang.languageCode == 'km'
            ? 'កំពុងស្តាប់ និងបម្លែងសំឡេង...'
            : 'Listening and transcribing...';
      });

      // Start device STT listening
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          if (mounted) {
            setState(() {
              _recognizedText = result.recognizedWords;
            });
          }
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
        // ignore: deprecated_member_use
        localeId: _currentLocale,
      );

      // Play audio file
      _playerSub = _player.onPlayerComplete.listen((_) async {
        await Future.delayed(const Duration(milliseconds: 800));
        await _speech.stop();
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _statusMessage = '';
          });
          if (_recognizedText.trim().isNotEmpty) {
            widget.onCompleted(_recognizedText);
          }
        }
      });

      Source source;
      if (kIsWeb && _audioBytes != null) {
        source = BytesSource(_audioBytes!);
      } else if (_localAudioFile != null && await _localAudioFile!.exists()) {
        source = DeviceFileSource(_localAudioFile!.path);
      } else {
        final rawUrl = widget.message.mediaUrl.isNotEmpty
            ? widget.message.mediaUrl
            : widget.message.content;
        source = UrlSource(resolveFileUrl(rawUrl));
      }

      await _player.play(source);
    } on PlatformException catch (e) {
      debugPrint('[VoiceTranscription] Live STT PlatformException: ${e.code} - ${e.message}');
      if (mounted) {
        final isNotAvailable = e.code == 'recognizerNotAvailable' ||
            (e.message?.toLowerCase().contains('not available') ?? false);
        setState(() {
          _isInitializing = false;
          _isProcessing = false;
          _statusMessage = isNotAvailable
              ? (widget.lang.languageCode == 'km'
                  ? 'ឧបករណ៍នេះមិនទាន់មាន Google Speech Recognition (Speech-to-Text) ទេ។ សូមដំឡើង ឬបើក Speech Services លើទូរស័ព្ទ។'
                  : 'Speech Recognition (Google Speech Services) is not available on this device.')
              : widget.lang.tr('transcription_failed');
        });
      }
    } catch (e) {
      debugPrint('[VoiceTranscription] Live STT exception: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isProcessing = false;
          _statusMessage = widget.lang.tr('transcription_failed');
        });
      }
    }
  }

  void _switchLocale(String newLocale) {
    if (_currentLocale == newLocale) return;
    setState(() {
      _currentLocale = newLocale;
      _recognizedText = '';
    });
    _initAndStart();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header with language selector
          Row(
            children: [
              const Icon(
                Icons.subtitles_rounded,
                color: Colors.purpleAccent,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.lang.tr('transcription_result'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              // Language toggle buttons
              ChoiceChip(
                label: const Text('🇰🇭 KM', style: TextStyle(fontSize: 12)),
                selected: _currentLocale.startsWith('km'),
                onSelected: (_) => _switchLocale('km_KH'),
                selectedColor: Colors.purpleAccent.withValues(alpha: 0.2),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('🇺🇸 EN', style: TextStyle(fontSize: 12)),
                selected: _currentLocale.startsWith('en'),
                onSelected: (_) => _switchLocale('en_US'),
                selectedColor: Colors.purpleAccent.withValues(alpha: 0.2),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Result content area
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 110, maxHeight: 220),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.surfaceContainerHighest
                  : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: SingleChildScrollView(
              child: _isInitializing || (_isProcessing && _recognizedText.isEmpty)
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 16),
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.purpleAccent,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _statusMessage,
                          style: TextStyle(
                            fontSize: 14,
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    )
                  : SelectableText(
                      _recognizedText.isNotEmpty
                          ? _recognizedText
                          : (_statusMessage.isNotEmpty
                              ? _statusMessage
                              : (widget.lang.languageCode == 'km'
                                  ? 'ពុំអាចបម្លែងសំឡេងបានទេ'
                                  : 'No transcript recognized.')),
                      style: TextStyle(
                        fontSize: 15.5,
                        height: 1.45,
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 20),

          // Action buttons
          Row(
            children: [
              if (_recognizedText.isNotEmpty) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _recognizedText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(widget.lang.tr('copied_to_clipboard')),
                          duration: const Duration(seconds: 1),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(widget.lang.tr('copy_text')),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ] else if (!_isInitializing && !_isProcessing) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _initAndStart,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(widget.lang.languageCode == 'km' ? 'ព្យាយាមម្ដងទៀត' : 'Retry'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.purpleAccent,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(widget.lang.languageCode == 'km' ? 'បិទ' : 'Close'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TranscriptionResultDialog extends StatelessWidget {
  final String text;
  final LanguageProvider lang;

  const _TranscriptionResultDialog({
    required this.text,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              const Icon(
                Icons.subtitles_rounded,
                color: Colors.purpleAccent,
                size: 24,
              ),
              const SizedBox(width: 10),
              Text(
                lang.tr('transcription_result'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.surfaceContainerHighest
                  : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: SelectableText(
              text,
              style: TextStyle(
                fontSize: 15.5,
                height: 1.45,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(lang.tr('copied_to_clipboard')),
                        duration: const Duration(seconds: 1),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text(lang.tr('copy_text')),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.purpleAccent,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(lang.languageCode == 'km' ? 'បិទ' : 'Close'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
