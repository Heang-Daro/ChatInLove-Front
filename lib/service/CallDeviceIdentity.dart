import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Stable per-installation device identity used by call signaling and CallKit.
class CallDeviceIdentity {
  static const _key = 'love_in_chat_call_device_id';
  static String? _cached;

  static String get cachedId => _cached ?? '';

  static Future<String> getOrCreate() async {
    if (_cached != null && _cached!.isNotEmpty) return _cached!;

    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_key);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await prefs.setString(_key, id);
    }
    _cached = id;
    return id;
  }
}

