import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/service/NotificationService.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _loading = true;
  bool _messagesEnabled = true;
  bool _soundEnabled = true;
  bool _vibrateEnabled = true;
  bool _callSoundEnabled = true;
  bool _permissionGranted = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final msg = await NotificationService.isMessagesEnabled();
    final snd = await NotificationService.isSoundEnabled();
    final vib = await NotificationService.isVibrateEnabled();
    final callSnd = await NotificationService.isCallSoundEnabled();
    final perm = await NotificationService.isPermissionGranted();
    if (!mounted) return;
    setState(() {
      _messagesEnabled = msg;
      _soundEnabled = snd;
      _vibrateEnabled = vib;
      _callSoundEnabled = callSnd;
      _permissionGranted = perm;
      _loading = false;
    });
  }

  Future<void> _requestOrOpenSettings() async {
    final granted = await NotificationService.requestPermission();
    if (!granted && !kIsWeb) {
      await openAppSettings();
    }
    final refreshed = await NotificationService.isPermissionGranted();
    if (mounted) {
      if (refreshed) {
        final auth = context.read<AuthProvider>();
        unawaited(auth.syncFcmToken());
        unawaited(auth.syncPushTokens());
      }
      setState(() => _permissionGranted = refreshed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        backgroundColor: Colors.pinkAccent,
        foregroundColor: Colors.white,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!_permissionGranted) ...[
                  Card(
                    color: Colors.pink.shade50,
                    elevation: 1,
                    child: ListTile(
                      leading: const Icon(
                        Icons.notifications_off_outlined,
                        color: Colors.pinkAccent,
                      ),
                      title: const Text(
                        'Notifications are disabled',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Enable system notification permission to receive alerts.',
                      ),
                      trailing: TextButton(
                        onPressed: _requestOrOpenSettings,
                        child: const Text('Enable'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const Text(
                  'Messages',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.pinkAccent,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  elevation: 2,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        activeThumbColor: Colors.pinkAccent,
                        secondary: const Icon(
                          Icons.notifications_active_outlined,
                          color: Colors.pinkAccent,
                        ),
                        title: const Text('Message notifications'),
                        subtitle: const Text('Show alerts for new messages'),
                        value: _messagesEnabled,
                        onChanged: (v) async {
                          setState(() => _messagesEnabled = v);
                          await NotificationService.setMessagesEnabled(v);
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        activeThumbColor: Colors.pinkAccent,
                        secondary: const Icon(
                          Icons.volume_up_outlined,
                          color: Colors.pinkAccent,
                        ),
                        title: const Text('Notification sound'),
                        subtitle: const Text('Play a sound for new messages'),
                        value: _soundEnabled,
                        onChanged: _messagesEnabled
                            ? (v) async {
                                setState(() => _soundEnabled = v);
                                await NotificationService.setSoundEnabled(v);
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        activeThumbColor: Colors.pinkAccent,
                        secondary: const Icon(
                          Icons.vibration_outlined,
                          color: Colors.pinkAccent,
                        ),
                        title: const Text('Vibrate'),
                        subtitle:
                            const Text('Vibrate when a new message arrives'),
                        value: _vibrateEnabled,
                        onChanged: _messagesEnabled
                            ? (v) async {
                                setState(() => _vibrateEnabled = v);
                                await NotificationService.setVibrateEnabled(v);
                              }
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Calls',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.pinkAccent,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  elevation: 2,
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    activeThumbColor: Colors.pinkAccent,
                    secondary: const Icon(
                      Icons.ring_volume_outlined,
                      color: Colors.pinkAccent,
                    ),
                    title: const Text('Call ringtone & ringback'),
                    subtitle: const Text(
                      'Play ringtone on incoming calls and ringback when ringing',
                    ),
                    value: _callSoundEnabled,
                    onChanged: (v) async {
                      setState(() => _callSoundEnabled = v);
                      await NotificationService.setCallSoundEnabled(v);
                    },
                  ),
                ),
                if (!kIsWeb) ...[
                  const SizedBox(height: 20),
                  Card(
                    elevation: 1,
                    child: ListTile(
                      leading: const Icon(
                        Icons.tune_outlined,
                        color: Colors.pinkAccent,
                      ),
                      title: const Text('System notification settings'),
                      subtitle: Text(
                        _permissionGranted
                            ? 'Permission granted'
                            : 'Permission required',
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () => openAppSettings(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
