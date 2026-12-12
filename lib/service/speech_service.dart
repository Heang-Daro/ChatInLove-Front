import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class SpeechService extends ChangeNotifier {
  static final SpeechService _instance = SpeechService._internal();
  factory SpeechService() => _instance;
  SpeechService._internal();

  final SpeechToText _speech = SpeechToText();

  bool _isInitialized = false;
  bool _isAvailable = false;
  bool _isListening = false;
  String _currentLocaleId = 'km_KH';
  String _baseDraftText = '';
  String? _errorMessage;

  bool get isInitialized => _isInitialized;
  bool get isAvailable => _isAvailable;
  bool get isListening => _isListening;
  String get currentLocaleId => _currentLocaleId;
  String? get errorMessage => _errorMessage;

  /// Initialize Speech-to-Text engine.
  Future<bool> initialize() async {
    if (_isInitialized) return _isAvailable;

    try {
      _isAvailable = await _speech.initialize(
        onError: _onError,
        onStatus: _onStatus,
        debugLogging: kDebugMode,
      );
      _isInitialized = true;

      if (_isAvailable) {
        final locales = await _speech.locales();
        final hasKhmer = locales.any((l) => l.localeId.toLowerCase().startsWith('km'));
        if (!hasKhmer && !kIsWeb) {
          debugPrint('[SpeechService] Khmer locale not installed on device, fallback to en_US');
          _currentLocaleId = 'en_US';
        }
      }
    } catch (e) {
      debugPrint('[SpeechService] Initialization exception: $e');
      _isAvailable = false;
      _isInitialized = true;
      _errorMessage = 'Speech recognition unavailable';
    }

    notifyListeners();
    return _isAvailable;
  }

  /// Toggle dictation language between Khmer (`km_KH`) and English (`en_US`).
  void setLocale(String localeId) {
    if (_currentLocaleId != localeId) {
      _currentLocaleId = localeId;
      if (_isListening) {
        stopListening();
      }
      notifyListeners();
    }
  }

  /// Start live microphone dictation with partial results streaming into controller.
  Future<void> startListening({
    required TextEditingController controller,
    String? preferredLocale,
  }) async {
    if (!_isInitialized) {
      final ok = await initialize();
      if (!ok) return;
    }

    if (_isListening) {
      await stopListening();
      return;
    }

    _errorMessage = null;
    _baseDraftText = controller.text;
    if (_baseDraftText.isNotEmpty && !_baseDraftText.endsWith(' ')) {
      _baseDraftText += ' ';
    }

    final targetLocale = preferredLocale ?? _currentLocaleId;

    try {
      _isListening = true;
      notifyListeners();

      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          final newWords = result.recognizedWords;
          final combined = _baseDraftText + newWords;
          controller.text = combined;
          controller.selection = TextSelection.fromPosition(
            TextPosition(offset: combined.length),
          );
          notifyListeners();
        },
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
        // ignore: deprecated_member_use
        localeId: targetLocale,
      );
    } catch (e) {
      debugPrint('[SpeechService] Listen error: $e');
      _isListening = false;
      _errorMessage = 'Could not start dictation';
      notifyListeners();
    }
  }

  /// Stop listening and finalize transcript.
  Future<void> stopListening() async {
    if (!_isListening) return;

    try {
      await _speech.stop();
    } catch (_) {}

    _isListening = false;
    notifyListeners();
  }

  /// Cancel listening immediately.
  Future<void> cancelListening() async {
    try {
      await _speech.cancel();
    } catch (_) {}

    _isListening = false;
    notifyListeners();
  }

  void _onError(SpeechRecognitionError error) {
    debugPrint('[SpeechService] Error: ${error.errorMsg}');
    _isListening = false;
    _errorMessage = error.errorMsg;
    notifyListeners();
  }

  void _onStatus(String status) {
    debugPrint('[SpeechService] Status: $status');
    if (status == 'notListening' || status == 'done') {
      _isListening = false;
      notifyListeners();
    }
  }
}
