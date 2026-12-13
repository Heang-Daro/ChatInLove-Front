import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/service/ChatAppearanceService.dart';
import 'package:love_in_chat/service/pwa_install_service.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/LanguagePicker.dart';
import 'package:love_in_chat/util/PwaInstallHelper.dart';

import '../chat/chat_list_screen.dart';
import 'AccountSwitcherScreen.dart';
import 'CacheScreen.dart';
import 'MyBotsScreen.dart';
import 'account_settings_screen.dart';
import 'chat_settings_screen.dart';
import 'data_storage_screen.dart';
import 'device.dart';
import 'notification_settings_screen.dart';
import 'privacy_security_screen.dart';

/// Redesigned Material 3 Settings Screen.
/// Preserves all LanguageProvider translations, AuthProvider/ConversationProvider bindings, and navigation flows.
class SettingScreen extends StatelessWidget {
  final ValueChanged<ThemeMode>? onThemeChanged;
  final ThemeMode? currentThemeMode;

  const SettingScreen({
    super.key,
    this.onThemeChanged,
    this.currentThemeMode,
  });

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        // ── 1. PREFERENCES SECTION ──────────────────────────────────────────
        _SectionHeader(title: lang.tr('preferences').toUpperCase()),
        const SizedBox(height: 8),
        _SettingsGroupCard(
          children: [
            _SettingsTile(
              icon: Icons.language_rounded,
              iconColor: AppColors.primary,
              title: lang.tr('language'),
              subtitle: '${lang.currentLanguage.flag} ${lang.currentLanguage.nativeName} (${lang.currentLanguage.englishName})',
              onTap: () => showLanguagePickerSheet(context),
            ),
            if (onThemeChanged != null)
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                secondary: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                title: Text(
                  isDark ? lang.tr('dark_theme') : lang.tr('light_theme'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                    height: 1.3,
                  ),
                ),
                subtitle: Text(
                  currentThemeMode == ThemeMode.system
                      ? lang.tr('system_theme')
                      : (isDark
                          ? lang.tr('dark_theme')
                          : lang.tr('light_theme')),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
                value: isDark,
                activeTrackColor: AppColors.primary,
                onChanged: (val) =>
                    onThemeChanged!(val ? ThemeMode.dark : ThemeMode.light),
              ),
            ValueListenableBuilder<bool>(
              valueListenable: ChatAppearanceService.isWaterDropletEnabled,
              builder: (context, enabled, _) {
                return SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 2,
                  ),
                  secondary: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    lang.tr('water_droplets_effect'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                      height: 1.3,
                    ),
                  ),
                  subtitle: Text(
                    lang.tr('water_droplets_effect_subtitle'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  value: enabled,
                  activeTrackColor: AppColors.primary,
                  onChanged: (val) =>
                      ChatAppearanceService.toggleWaterDroplet(val),
                );
              },
            ),
            if (kIsWeb && !PwaInstallService.isStandalone)
              _SettingsTile(
                icon: Icons.install_mobile_rounded,
                iconColor: AppColors.primary,
                title: lang.tr('install_app'),
                subtitle: lang.tr('install_app_subtitle'),
                onTap: () => triggerPwaInstallFlow(context),
              ),
          ],
        ),
        const SizedBox(height: 20),

        // ── 2. ACCOUNT & BOTS SECTION ───────────────────────────────────────
        _SectionHeader(title: lang.tr('account_and_bots').toUpperCase()),
        const SizedBox(height: 8),
        _SettingsGroupCard(
          children: [
            _SettingsTile(
              icon: Icons.person_outline_rounded,
              iconColor: AppColors.primary,
              title: lang.tr('account'),
              subtitle: lang.tr('account_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AccountSettingsScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.switch_account_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('switch_account'),
              subtitle: lang.tr('switch_account_subtitle'),
              onTap: () => showSwitchAccountSheet(context),
            ),
            _SettingsTile(
              icon: Icons.smart_toy_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('my_bots'),
              subtitle: lang.tr('my_bots_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyBotsScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.palette_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('appearance_and_wallpapers'),
              subtitle: lang.tr('appearance_and_wallpapers_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ChatSettingsScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.notifications_none_rounded,
              iconColor: AppColors.primary,
              title: lang.tr('notifications'),
              subtitle: lang.tr('notifications_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NotificationSettingsScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.lock_outline_rounded,
              iconColor: AppColors.primary,
              title: lang.tr('privacy_security'),
              subtitle: lang.tr('privacy_security_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PrivacySecurityScreen()),
              ),
            ),
            const DeviceSecurityTile(),
          ],
        ),
        const SizedBox(height: 20),

        // ── 3. DATA & STORAGE SECTION ───────────────────────────────────────
        _SectionHeader(title: lang.tr('data_and_storage').toUpperCase()),
        const SizedBox(height: 8),
        _SettingsGroupCard(
          children: [
            _SettingsTile(
              icon: Icons.offline_bolt_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('offline_chats'),
              subtitle: lang.tr('offline_chats_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ChatListScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.data_usage_rounded,
              iconColor: AppColors.primary,
              title: lang.tr('data_storage'),
              subtitle: lang.tr('data_storage_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DataStorageScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.sd_storage_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('storage'),
              subtitle: lang.tr('storage_subtitle'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CacheScreen()),
              ),
            ),
            _SettingsTile(
              icon: Icons.cleaning_services_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('clear_local_cache'),
              subtitle: lang.tr('clear_local_cache_subtitle'),
              onTap: () async {
                final auth = context.read<AuthProvider>();
                final conversations = context.read<ConversationProvider>();
                await conversations.clearLocalCache(auth);
                await conversations.fetchConversations(auth);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(lang.tr('local_cache_cleared'), style: const TextStyle(fontWeight: FontWeight.w500)),
                    backgroundColor: AppColors.primary,
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 20),

        // ── 4. SUPPORT & LEGAL SECTION ──────────────────────────────────────
        _SectionHeader(title: lang.tr('support_legal').toUpperCase()),
        const SizedBox(height: 8),
        _SettingsGroupCard(
          children: [
            _SettingsTile(
              icon: Icons.privacy_tip_outlined,
              iconColor: AppColors.primary,
              title: lang.tr('privacy_policy'),
              subtitle: lang.tr('privacy_policy_subtitle'),
              onTap: () {},
            ),
          ],
        ),
      ],
        ),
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

// ── Settings Tile Component ──────────────────────────────────────────────────
class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
          height: 1.3,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
      trailing: trailing ?? (onTap != null ? const Icon(Icons.chevron_right_rounded, size: 20) : null),
      onTap: onTap,
    );
  }
}
