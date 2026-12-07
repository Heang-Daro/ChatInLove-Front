import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'web_notification.dart' as web_notif;

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static const String _channelId = 'chat_messages_channel';
  static const String _channelName = 'Chat Messages';
  static const String _channelDescription = 'Notifications for incoming chat messages';

  static const String _kMessagesEnabled = 'notif_messages_enabled';
  static const String _kSoundEnabled = 'notif_sound_enabled';
  static const String _kVibrateEnabled = 'notif_vibrate_enabled';
  static const String _kCallSoundEnabled = 'notif_call_sound_enabled';

  static Future<bool> isMessagesEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kMessagesEnabled) ?? true;
  }

  static Future<void> setMessagesEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kMessagesEnabled, value);
  }

  static Future<bool> isSoundEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kSoundEnabled) ?? true;
  }

  static Future<void> setSoundEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSoundEnabled, value);
  }

  static Future<bool> isVibrateEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kVibrateEnabled) ?? true;
  }

  static Future<void> setVibrateEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kVibrateEnabled, value);
  }

  static Future<bool> isCallSoundEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kCallSoundEnabled) ?? true;
  }

  static Future<void> setCallSoundEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kCallSoundEnabled, value);
  }

  static Future<bool> isPermissionGranted() async {
    if (kIsWeb) return await requestPermission();
    final status = await Permission.notification.status;
    return status.isGranted || status.isLimited;
  }

  static bool _initialized = false;

  static Future<void> _ensurePluginAndChannelInitialized() async {
    if (kIsWeb || _initialized) return;

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('ic_stat_inlove');

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );

    await _notificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('Notification tapped with payload: ${response.payload}');
      },
    );

    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: _channelDescription,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidImplementation != null) {
      await androidImplementation.createNotificationChannel(channel);
    }
    _initialized = true;
  }

  /// Background-isolate-safe initialization (does not prompt for UI permissions).
  static Future<void> initializeForBackground() async {
    await _ensurePluginAndChannelInitialized();
  }

  static Future<void> initialize() async {
    if (kIsWeb) {
      await web_notif.registerServiceWorker();
      return;
    }

    await _ensurePluginAndChannelInitialized();
    await requestPermission();
  }

  static Future<bool> requestPermission() async {
    if (kIsWeb) {
      await web_notif.registerServiceWorker();
      return await web_notif.requestWebPermission();
    }

    final status = await Permission.notification.status;
    if (status.isDenied || status.isPermanentlyDenied) {
      final requested = await Permission.notification.request();
      return requested.isGranted || requested.isLimited;
    }

    return status.isGranted || status.isLimited;
  }

  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!await isMessagesEnabled()) return;

    if (kIsWeb) {
      final granted = await requestPermission();
      if (granted) {
        web_notif.showWebNotification(title, body, tag: payload);
      }
      return;
    }

    await _ensurePluginAndChannelInitialized();

    final playSound = await isSoundEnabled();
    final enableVibration = await isVibrateEnabled();

    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      icon: 'ic_stat_inlove',
      color: const Color(0xFFFF4081),
      largeIcon: const DrawableResourceAndroidBitmap('ic_notif_large'),
      importance: Importance.max,
      priority: Priority.high,
      playSound: playSound,
      enableVibration: enableVibration,
      styleInformation: const BigTextStyleInformation(''),
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    try {
      await _notificationsPlugin.show(
        id,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
    } on PlatformException catch (e) {
      if (e.code == 'invalid_large_icon' || e.code == 'invalid_icon') {
        final fallbackDetails = NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            color: const Color(0xFFFF4081),
            importance: Importance.max,
            priority: Priority.high,
            playSound: playSound,
            enableVibration: enableVibration,
            styleInformation: const BigTextStyleInformation(''),
          ),
        );
        await _notificationsPlugin.show(
          id,
          title,
          body,
          fallbackDetails,
          payload: payload,
        );
      } else {
        rethrow;
      }
    }
  }
}
