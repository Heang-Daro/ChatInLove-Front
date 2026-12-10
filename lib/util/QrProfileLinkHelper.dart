/// Utility helper for generating and parsing ChatInLove profile QR link payloads.
/// Supports canonical URLs (`https://chat-in-love.org.dr/u/<username>`), `@username`,
/// `inlove://u/<username>`, or raw usernames.
class QrProfileLinkHelper {
  QrProfileLinkHelper._();

  static const String canonicalHost = 'chat-in-love.org.dr';
  static const String baseProfileUrl = 'https://$canonicalHost/u/';

  /// Generates the canonical profile QR link payload for a given [username].
  static String buildProfileLink(String username) {
    final clean = username.trim().replaceAll('@', '');
    if (clean.isEmpty) return baseProfileUrl;
    return '$baseProfileUrl$clean';
  }

  /// Parses any QR code payload, link, or username into a clean username.
  /// Returns null if [payload] is empty or invalid.
  static String? extractUsername(String? payload) {
    if (payload == null) return null;
    var raw = payload.trim();
    if (raw.isEmpty) return null;

    // 1. Direct web URL containing /u/ or /user/
    if (raw.contains('/u/')) {
      final parts = raw.split('/u/');
      if (parts.length > 1) {
        final candidate = parts.last.split('/')[0].split('?')[0].split('#')[0].trim();
        if (candidate.isNotEmpty) return candidate.replaceAll('@', '');
      }
    }

    // 2. Custom URI scheme inlove://u/<username>
    if (raw.startsWith('inlove://')) {
      final clean = raw.replaceAll('inlove://u/', '').replaceAll('inlove://', '');
      final candidate = clean.split('/')[0].split('?')[0].trim();
      if (candidate.isNotEmpty) return candidate.replaceAll('@', '');
    }

    // 3. Raw URL with path
    try {
      final uri = Uri.parse(raw);
      if (uri.hasAbsolutePath && uri.pathSegments.isNotEmpty) {
        final lastSegment = uri.pathSegments.last.trim();
        if (lastSegment.isNotEmpty) return lastSegment.replaceAll('@', '');
      }
    } catch (_) {}

    // 4. Raw @username or plaintext username string
    var candidate = raw.replaceAll('@', '').trim();
    if (candidate.contains(' ')) {
      candidate = candidate.split(' ')[0].trim();
    }

    if (candidate.length >= 2 && candidate.length <= 40) {
      return candidate;
    }

    return null;
  }
}
