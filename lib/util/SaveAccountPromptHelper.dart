import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';

/// Prompts the user to save login info if the active account is not yet saved
/// in secure storage. Returns true if saved, false if "Not Now", or null if dismissed/already saved.
Future<bool?> promptSaveAccountIfNeeded(
  BuildContext context, {
  required AuthProvider auth,
}) async {
  final uid = auth.currentUserId;
  if (uid == null || uid.isEmpty) return null;

  final isSaved = await auth.isCurrentAccountSaved();
  if (isSaved) return true;

  final displayName = auth.currentUser?.username ??
      auth.currentUser?.email ??
      '';

  if (!context.mounted) return null;
  final lang = context.read<LanguageProvider>();

  final saveConfirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      final bodyText = lang
          .tr('save_login_info_body')
          .replaceAll('{name}', displayName);

      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        icon: const Icon(
          Icons.bookmark_add_rounded,
          size: 32,
          color: Colors.pinkAccent,
        ),
        title: Text(
          lang.tr('save_login_info_title'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold, height: 1.35),
        ),
        content: Text(
          bodyText,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant, height: 1.4),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              lang.tr('not_now'),
              style: const TextStyle(height: 1.35),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.pinkAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              lang.tr('save'),
              style: const TextStyle(height: 1.35),
            ),
          ),
        ],
      );
    },
  );

  if (saveConfirmed == true) {
    await auth.saveCurrentAccount();
  }
  return saveConfirmed;
}
