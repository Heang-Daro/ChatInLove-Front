import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/service/NotificationService.dart';
import 'package:love_in_chat/theme/app_colors.dart';

/// Refactored Material 3 Notification Settings Screen.
/// Preserves all NotificationService preferences, FCM token syncing, and system permission flows.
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
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                // ── Permission Alert Banner ──────────────────────────────────
                if (!_permissionGranted) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.notifications_off_rounded,
                            color: AppColors.primary,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Notifications Disabled',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Enable system permissions to receive message & call alerts.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: _requestOrOpenSettings,
                          child: const Text('Enable', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // ── 1. MESSAGE ALERTS SECTION ──────────────────────────────
                const _SectionHeader(title: 'MESSAGE ALERTS'),
                const SizedBox(height: 8),
                _SettingsGroupCard(
                  children: [
                    _NotificationSwitchTile(
                      icon: Icons.notifications_active_rounded,
                      title: 'Message Notifications',
                      subtitle: 'Show alerts for new messages',
                      value: _messagesEnabled,
                      onChanged: (v) async {
                        setState(() => _messagesEnabled = v);
                        await NotificationService.setMessagesEnabled(v);
                      },
                    ),
                    _NotificationSwitchTile(
                      icon: Icons.volume_up_rounded,
                      title: 'Notification Sound',
                      subtitle: 'Play a sound when a message arrives',
                      value: _soundEnabled,
                      enabled: _messagesEnabled,
                      onChanged: (v) async {
                        setState(() => _soundEnabled = v);
                        await NotificationService.setSoundEnabled(v);
                      },
                    ),
                    _NotificationSwitchTile(
                      icon: Icons.vibration_rounded,
                      title: 'Vibrate',
                      subtitle: 'Vibrate when a new message arrives',
                      value: _vibrateEnabled,
                      enabled: _messagesEnabled,
                      onChanged: (v) async {
                        setState(() => _vibrateEnabled = v);
                        await NotificationService.setVibrateEnabled(v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ── 2. CALL ALERTS SECTION ─────────────────────────────────
                const _SectionHeader(title: 'CALL ALERTS'),
                const SizedBox(height: 8),
                _SettingsGroupCard(
                  children: [
                    _NotificationSwitchTile(
                      icon: Icons.ring_volume_rounded,
                      title: 'Call Ringtone & Ringback',
                      subtitle: 'Play ringtone on incoming calls and ringback when calling',
                      value: _callSoundEnabled,
                      onChanged: (v) async {
                        setState(() => _callSoundEnabled = v);
                        await NotificationService.setCallSoundEnabled(v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ── 3. SYSTEM PERMISSIONS SECTION ───────────────────────────
                if (!kIsWeb) ...[
                  const _SectionHeader(title: 'SYSTEM PERMISSIONS'),
                  const SizedBox(height: 8),
                  _SettingsGroupCard(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
                        ),
                        title: const Text(
                          'System Notification Settings',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, height: 1.3),
                        ),
                        subtitle: Text(
                          _permissionGranted ? 'Permission granted' : 'Permission required',
                          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant, height: 1.35),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                        onTap: () => openAppSettings(),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

// ── Section Header Component ────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// ── Grouped Surface Card Container ──────────────────────────────────────────
class _SettingsGroupCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsGroupCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dividerColor = colorScheme.outlineVariant.withValues(alpha: 0.3);

    final List<Widget> dividedChildren = [];
    for (int i = 0; i < children.length; i++) {
      dividedChildren.add(children[i]);
      if (i < children.length - 1) {
        dividedChildren.add(Divider(
          height: 1,
          indent: 58,
          endIndent: 16,
          color: dividerColor,
        ));
      }
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dividerColor),
      ),
      child: Column(children: dividedChildren),
    );
  }
}

// ── Notification Switch Tile Component ──────────────────────────────────────
class _NotificationSwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  const _NotificationSwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      secondary: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: enabled ? 0.12 : 0.05),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          color: enabled ? AppColors.primary : colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          height: 1.3,
          color: enabled ? colorScheme.onSurface : colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12,
          color: colorScheme.onSurfaceVariant.withValues(alpha: enabled ? 1.0 : 0.5),
          height: 1.35,
        ),
      ),
      value: value,
      activeTrackColor: AppColors.primary.withValues(alpha: 0.5),
      activeThumbColor: AppColors.primary,
      onChanged: enabled ? onChanged : null,
    );
  }
}
