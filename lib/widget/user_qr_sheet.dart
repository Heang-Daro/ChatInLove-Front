import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/theme/app_colors.dart';
import 'package:love_in_chat/util/QrProfileLinkHelper.dart';

/// Shows a Material 3 Bottom Sheet displaying the user's high-contrast Profile QR Code.
void showUserQrSheet({
  required BuildContext context,
  required String username,
  String? displayName,
  String? profileImageUrl,
}) {
  final qrPayload = QrProfileLinkHelper.buildProfileLink(username);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) {
      final colors = Theme.of(ctx).colorScheme;
      final lang = ctx.watch<LanguageProvider>();
      final isDark = Theme.of(ctx).brightness == Brightness.dark;

      final name = (displayName != null && displayName.isNotEmpty)
          ? displayName
          : username;
      final initials = name.isNotEmpty ? name[0].toUpperCase() : '?';
      final hasAvatar = profileImageUrl != null && profileImageUrl.isNotEmpty;

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // User Avatar
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  gradient: AppColors.brandGradient,
                  shape: BoxShape.circle,
                ),
                child: CircleAvatar(
                  radius: 32,
                  backgroundColor: colors.surface,
                  child: hasAvatar
                      ? ClipOval(
                          child: Image.network(
                            resolveFileUrl(profileImageUrl),
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Text(
                              initials,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        )
                      : Text(
                          initials,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: colors.primary,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),

              // Display Name
              Text(
                name,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: colors.onSurface,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 2),

              // Handle
              Text(
                '@$username',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),

              // High-Contrast White Padded QR Code Box
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.18),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: QrImageView(
                  data: qrPayload,
                  version: QrVersions.auto,
                  size: 200,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: colors.primary,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: colors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Actions: Copy Link
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: qrPayload));
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(lang.tr('copied_to_clipboard')),
                        duration: const Duration(seconds: 2),
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text(
                    'Copy Profile Link',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
