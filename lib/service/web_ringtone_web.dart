import 'dart:js_interop';

@JS('__playWebRingtone')
external JSBoolean? _jsPlayWebRingtone(JSString assetPath);

@JS('__stopWebRingtone')
external void _jsStopWebRingtone();

bool playWebRingtone(String assetPath) {
  try {
    return _jsPlayWebRingtone(assetPath.toJS)?.toDart ?? false;
  } catch (_) {
    return false;
  }
}

void stopWebRingtone() {
  try {
    _jsStopWebRingtone();
  } catch (_) {}
}
