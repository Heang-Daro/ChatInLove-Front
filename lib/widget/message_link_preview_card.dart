import 'package:any_link_preview/any_link_preview.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Helper utility to detect and extract valid web URLs from message text.
class LinkPreviewHelper {
  LinkPreviewHelper._();

  static final RegExp _urlRegExp = RegExp(
    r'(https?:\/\/[^\s<]+)',
    caseSensitive: false,
  );

  /// Extracts the first valid `http://` or `https://` URL from a message string.
  /// Returns null if no valid link is found or if it's a custom internal app link.
  static String? extractFirstUrl(String text) {
    if (text.trim().isEmpty) return null;

    // Ignore internal profile share or inlove deep links handled by custom cards
    if (text.contains('/u/') || text.contains('inlove://')) return null;

    final match = _urlRegExp.firstMatch(text);
    if (match != null) {
      final raw = match.group(0)?.trim();
      if (raw != null &&
          (raw.startsWith('http://') || raw.startsWith('https://'))) {
        return raw;
      }
    }
    return null;
  }
}

/// Modular Rich Link Preview Card displaying Open Graph title, description,
/// and thumbnail graphic for URLs found inside message text.
class MessageLinkPreviewCard extends StatelessWidget {
  final String text;
  final bool isMe;

  const MessageLinkPreviewCard({
    super.key,
    required this.text,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context) {
    final url = LinkPreviewHelper.extractFirstUrl(text);
    if (url == null) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AnyLinkPreview(
          link: url,
          displayDirection: UIDirection.uiDirectionHorizontal,
          cache: const Duration(days: 7),
          backgroundColor: isMe
              ? Colors.white.withValues(alpha: 0.18)
              : colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: 14,
          titleStyle: TextStyle(
            color: isMe ? Colors.white : colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 13.5,
            height: 1.35,
          ),
          bodyStyle: TextStyle(
            color: isMe ? Colors.white70 : colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            height: 1.35,
          ),
          errorWidget: const SizedBox.shrink(),
          placeholderWidget: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isMe
                  ? Colors.white.withValues(alpha: 0.12)
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isMe ? Colors.white70 : colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Loading link preview…',
                    style: TextStyle(
                      fontSize: 12,
                      color:
                          isMe ? Colors.white70 : colorScheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          onTap: () async {
            final uri = Uri.parse(url);
            if (await canLaunchUrl(uri)) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
        ),
      ),
    );
  }
}
