import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'NotificationService.dart';
import 'web_ringtone.dart' as web_ringtone;

/// Plays ringtone, outgoing ringback, and short call-state cues.
///
/// • Caller ringing (waiting)  → looping [playRingback]
/// • Callee incoming ring      → looping [playRingtone]
/// • Call answered / connected → one-shot [playConnected]
/// • Busy / declined / missed  → one-shot [playBusy]
/// • Call ended                → one-shot [playCallEnded]
///
/// Looping tones and one-shot feedback cues use separate players so stopping
/// the ringtone/ringback on dispose does not cut off an ending/busy cue.
class CallRingtoneService {
  CallRingtoneService._();

  static final _loopPlayer = AudioPlayer();
  static final _cuePlayer = AudioPlayer();
  static bool _playingLoop = false;
  static int _loopEpoch = 0;
  static bool _audioContextConfigured = false;

  static Future<void> _ensureAudioContexts() async {
    if (_audioContextConfigured || kIsWeb) return;
    _audioContextConfigured = true;
    final voipContext = AudioContext(
      android: const AudioContextAndroid(
        isSpeakerphoneOn: false,
        stayAwake: false,
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.voiceCommunicationSignalling,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.playAndRecord,
        options: const {
          AVAudioSessionOptions.mixWithOthers,
          AVAudioSessionOptions.allowBluetooth,
        },
      ),
    );
    try {
      await _loopPlayer.setAudioContext(voipContext);
    } catch (_) {}
    try {
      await _cuePlayer.setAudioContext(voipContext);
    } catch (_) {}
  }

  // ── Caller ringback (looping while waiting for answer) ────────────────────

  /// Play an outgoing ringback tone (caller hears this while ringing).
  static Future<void> playRingback() async {
    final epoch = ++_loopEpoch;
    if (!await NotificationService.isCallSoundEnabled()) return;
    if (epoch != _loopEpoch) return;
    await _playLoop('sounds/ringback.wav', epoch);
  }

  /// Play a short "tuut.. tuut.." tone while calling an offline/connecting user.
  static Future<void> playCalling() async {
    final epoch = ++_loopEpoch;
    if (!await NotificationService.isCallSoundEnabled()) return;
    if (epoch != _loopEpoch) return;
    await _playLoop('sounds/call_calling.wav', epoch);
  }

  // ── Callee ringtone (looping while incoming call rings) ───────────────────

  /// Play an incoming ringtone (callee hears this when a call arrives).
  static Future<void> playRingtone() async {
    final epoch = ++_loopEpoch;
    if (!await NotificationService.isCallSoundEnabled()) return;
    if (epoch != _loopEpoch) return;
    await _playLoop('sounds/ringtone.mp3', epoch);
  }

  // ── One-shot call-state cues ──────────────────────────────────────────────

  /// Short ascending chime when the call connects / is answered.
  static Future<void> playConnected() async {
    await stop();
    await _playCue('sounds/call_connected.wav');
  }

  /// Busy / declined / unreachable / no-answer tone when a call fails to connect.
  static Future<void> playBusy() async {
    await stop();
    await _playCue('sounds/call_busy.wav');
  }

  /// Soft descending tone when an active call ends.
  static Future<void> playCallEnded() async {
    await stop();
    await _playCue('sounds/call_ended.wav');
  }

  // ── Stop ──────────────────────────────────────────────────────────────────

  /// Stops looping ringtone / ringback without interrupting short one-shot cues.
  static Future<void> stop() async {
    _loopEpoch++;
    if (kIsWeb) {
      web_ringtone.stopWebRingtone();
    }
    final wasPlaying = _playingLoop;
    _playingLoop = false;
    if (!wasPlaying) return;
    try {
      await _ensureAudioContexts();
      await _loopPlayer.stop();
    } catch (_) {}
  }

  /// Stops both looping tones and any one-shot cue immediately.
  static Future<void> stopAll() async {
    await stop();
    try {
      await _cuePlayer.stop();
    } catch (_) {}
  }

  // ── Internal ──────────────────────────────────────────────────────────────

  static Future<void> _playLoop(String assetPath, int epoch) async {
    if (epoch != _loopEpoch) return;
    if (kIsWeb) {
      final played = web_ringtone.playWebRingtone(assetPath);
      if (played) {
        _playingLoop = true;
        return;
      }
    }
    try {
      await _ensureAudioContexts();
      await _loopPlayer.stop();
      if (epoch != _loopEpoch) return;
      await _loopPlayer.setReleaseMode(ReleaseMode.loop);
      if (epoch != _loopEpoch) return;
      await _loopPlayer.play(AssetSource(assetPath));
      if (epoch != _loopEpoch) {
        await _loopPlayer.stop();
        return;
      }
      _playingLoop = true;
    } catch (e) {
      debugPrint('[Ringtone] could not play loop $assetPath: $e');
      _playingLoop = false;
    }
  }

  static Future<void> _playCue(String assetPath) async {
    try {
      await _ensureAudioContexts();
      await _cuePlayer.stop();
      await _cuePlayer.setReleaseMode(ReleaseMode.stop);
      await _cuePlayer.play(AssetSource(assetPath));
    } catch (e) {
      debugPrint('[Ringtone] could not play cue $assetPath: $e');
    }
  }
}
