import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/service/pwa_install_service.dart';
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

class SettingScreen extends StatelessWidget {
  const SettingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(lang.tr('preferences'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pinkAccent)),
        const SizedBox(height: 10),
        Card(
          elevation: 2,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.language, color: Colors.pinkAccent),
                title: Text(lang.tr('language')),
                subtitle: Text('${lang.currentLanguage.flag} ${lang.currentLanguage.nativeName} (${lang.currentLanguage.englishName})'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => showLanguagePickerSheet(context),
              ),
              if (kIsWeb && !PwaInstallService.isStandalone) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.install_mobile, color: Colors.pinkAccent),
                  title: const Text('Install App (Add to Home Screen)'),
                  subtitle: const Text('ដំឡើងកម្មវិធីលើអេក្រង់ដើម ដើម្បីងាយប្រើ និងទទួល Notification'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => triggerPwaInstallFlow(context),
                ),
              ],
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.person_outline, color: Colors.pinkAccent),
                title: Text(lang.tr('account')),
                subtitle: Text(lang.tr('account_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountSettingsScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.switch_account_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('switch_account')),
                subtitle: Text(lang.tr('switch_account_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountSwitcherScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.smart_toy_outlined, color: Colors.pinkAccent),
                title: const Text('My Bots'),
                subtitle: const Text('Create and manage automated ChatInLove bots'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyBotsScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline, color: Colors.pinkAccent),
                title: Text(lang.tr('chat_settings')),
                subtitle: Text(lang.tr('chat_settings_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatSettingsScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.notifications_none_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('notifications')),
                subtitle: Text(lang.tr('notifications_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationSettingsScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.lock_outline, color: Colors.pinkAccent),
                title: Text(lang.tr('privacy_security')),
                subtitle: Text(lang.tr('privacy_security_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacySecurityScreen())),
              ),
              const Divider(height: 1),
              const DeviceSecurityTile(),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.offline_bolt_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('offline_chats')),
                subtitle: Text(lang.tr('offline_chats_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatListScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.data_usage_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('data_storage')),
                subtitle: Text(lang.tr('data_storage_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DataStorageScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.sd_storage_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('storage')),
                subtitle: Text(lang.tr('storage_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CacheScreen())),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined, color: Colors.pinkAccent),
                title: Text(lang.tr('clear_local_cache')),
                subtitle: Text(lang.tr('clear_local_cache_subtitle')),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  final auth = context.read<AuthProvider>();
                  final conversations = context.read<ConversationProvider>();
                  await conversations.clearLocalCache(auth);
                  await conversations.fetchConversations(auth);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(lang.tr('local_cache_cleared')), backgroundColor: Colors.pinkAccent),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(lang.tr('support_legal'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.pinkAccent)),
        const SizedBox(height: 10),
        Card(
          elevation: 2,
          child: ListTile(
            leading: const Icon(Icons.privacy_tip_outlined, color: Colors.pinkAccent),
            title: Text(lang.tr('privacy_policy')),
            subtitle: Text(lang.tr('privacy_policy_subtitle')),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () {},
          ),
        ),
      ],
    );
  }
}
