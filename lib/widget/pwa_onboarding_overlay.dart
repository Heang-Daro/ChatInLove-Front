import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../service/pwa_install_detector.dart';

const String pwaIosBannerDismissedAtKey = 'pwa_ios_safari_banner_dismissed_at';
const Duration pwaIosBannerDismissCooldown = Duration(days: 7);

/// Root-level two-stage PWA onboarding overlay for Flutter Web on iOS:
/// - Suppresses completely on non-web targets and already-installed standalone PWAs.
/// - Stage 1: Displays an "Open in Safari" overlay when launched inside an iOS
///   in-app browser (Telegram, Messenger, Facebook, Instagram, WKWebView).
/// - Stage 2: Displays a dismissible floating "Install App" banner in iOS Safari
///   that opens a 3-step visual bottom sheet with a pulsing downward Share arrow.
class PwaOnboardingOverlay extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final Duration dismissCooldown;

  @visibleForTesting
  final PwaEnvironment? debugEnvironmentOverride;

  const PwaOnboardingOverlay({
    super.key,
    required this.child,
    this.enabled = true,
    this.dismissCooldown = pwaIosBannerDismissCooldown,
    this.debugEnvironmentOverride,
  });

  @override
  State<PwaOnboardingOverlay> createState() => _PwaOnboardingOverlayState();
}

class _PwaOnboardingOverlayState extends State<PwaOnboardingOverlay> {
  bool _prefsLoaded = false;
  bool _safariBannerDismissed = false;
  bool _inAppDismissed = false;
  bool _sheetOpen = false;

  PwaEnvironment get _environment =>
      widget.debugEnvironmentOverride ?? PwaInstallDetector.detect();

  bool get _isWebActive =>
      kIsWeb || widget.debugEnvironmentOverride != null;

  @override
  void initState() {
    super.initState();
    _loadPersistedDismissal();
  }

  @override
  void didUpdateWidget(covariant PwaOnboardingOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.debugEnvironmentOverride != widget.debugEnvironmentOverride) {
      if (!_prefsLoaded) {
        _loadPersistedDismissal();
      }
    }
  }

  Future<void> _loadPersistedDismissal() async {
    if (!mounted || !_isWebActive) return;
    final env = _environment;
    if (!env.shouldShowIosSafariInstallBanner) {
      if (!_prefsLoaded && mounted) {
        setState(() => _prefsLoaded = true);
      }
      return;
    }

    var dismissed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = prefs.getInt(pwaIosBannerDismissedAtKey);
      if (ts != null && ts > 0) {
        final dismissedAt = DateTime.fromMillisecondsSinceEpoch(ts);
        if (DateTime.now().difference(dismissedAt) < widget.dismissCooldown) {
          dismissed = true;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _safariBannerDismissed = dismissed;
        _prefsLoaded = true;
      });
    }
  }

  Future<void> _dismissSafariBanner() async {
    if (mounted) {
      setState(() => _safariBannerDismissed = true);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        pwaIosBannerDismissedAtKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  Future<void> _openSafariInstallSheet() async {
    if (_sheetOpen || !mounted) return;
    setState(() => _sheetOpen = true);
    try {
      await showIosSafariInstallSheet(context);
    } finally {
      if (mounted) {
        setState(() => _sheetOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isWebActive || !widget.enabled) {
      return widget.child;
    }

    final env = _environment;
    if (!env.isWeb || env.isStandalone || !env.isIos) {
      return widget.child;
    }

    final showStage1 = env.shouldShowInAppBrowserBlocker && !_inAppDismissed;
    final showStage2 = env.shouldShowIosSafariInstallBanner &&
        _prefsLoaded &&
        !_safariBannerDismissed &&
        !_sheetOpen;

    return SizedBox.expand(
      child: Stack(
        children: [
          widget.child,
          if (showStage1)
            Positioned.fill(
              child: IosInAppBrowserOverlay(
                environment: env,
                onDismiss: () => setState(() => _inAppDismissed = true),
              ),
            )
          else if (showStage2)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: IosSafariInstallBanner(
                        onInstallTap: _openSafariInstallSheet,
                        onDismissTap: _dismissSafariBanner,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Stage 1: Modal overlay guiding iOS users out of Telegram / Messenger / FB / IG
/// in-app browsers into Safari so PWA installation and Web Push notifications work.
class IosInAppBrowserOverlay extends StatefulWidget {
  final PwaEnvironment environment;
  final VoidCallback onDismiss;

  const IosInAppBrowserOverlay({
    super.key,
    required this.environment,
    required this.onDismiss,
  });

  @override
  State<IosInAppBrowserOverlay> createState() => _IosInAppBrowserOverlayState();
}

class _IosInAppBrowserOverlayState extends State<IosInAppBrowserOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrowController;
  late final Animation<double> _arrowOffset;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _arrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _arrowOffset = CurvedAnimation(
      parent: _arrowController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _arrowController.dispose();
    super.dispose();
  }

  Future<void> _copyLink() async {
    final url = widget.environment.currentUrl.trim();
    final target = url.isNotEmpty ? url : 'https://chat-in-love-front.vercel.app/';
    await Clipboard.setData(ClipboardData(text: target));
    if (!mounted) return;
    setState(() => _copied = true);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Link copied! Open Safari and paste to continue.'),
          duration: Duration(seconds: 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hintLocation = widget.environment.menuHintLocation;
    final isBottomRight = hintLocation == PwaMenuHintLocation.bottomRight;
    final browserName = widget.environment.inAppBrowserDisplayName;

    return Material(
      color: Colors.black.withValues(alpha: 0.64),
      child: Stack(
        children: [
          // Centered explanation card
          Center(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: SingleChildScrollView(
                    child: Card(
                      elevation: 14,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      color: isDark ? const Color(0xFF1E1B24) : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.pinkAccent.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      'Opened in $browserName',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.pinkAccent,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: widget.onDismiss,
                                  icon: const Icon(Icons.close, size: 20),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Dismiss',
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFFF4D8D),
                                    Color(0xFFFF758C),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: const Icon(
                                Icons.explore_rounded,
                                color: Colors.white,
                                size: 32,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Open in Safari',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Installing In Love on your Home Screen and receiving incoming call & message notifications requires Safari.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.38,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _OverlayStepLine(
                                    number: '1',
                                    text:
                                        "Tap the menu (••• / compass icon) at the ${isBottomRight ? 'bottom-right' : 'top-right'} of your screen.",
                                  ),
                                  const SizedBox(height: 10),
                                  const _OverlayStepLine(
                                    number: '2',
                                    text: "Select 'Open in Safari'.",
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _copyLink,
                                icon: Icon(
                                  _copied
                                      ? Icons.check_rounded
                                      : Icons.copy_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  _copied ? 'Link Copied!' : 'Copy Link',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.pinkAccent,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            TextButton(
                              onPressed: widget.onDismiss,
                              child: Text(
                                'Continue here anyway',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Animated directional hint rendered above card without blocking card taps
          IgnorePointer(
            child: SafeArea(
              child: Align(
                alignment:
                    isBottomRight ? Alignment.bottomRight : Alignment.topRight,
                child: Padding(
                  padding: EdgeInsets.only(
                    right: 14,
                    top: isBottomRight ? 0 : 8,
                    bottom: isBottomRight ? 10 : 0,
                  ),
                  child: AnimatedBuilder(
                    animation: _arrowOffset,
                    builder: (context, child) {
                      final shift = _arrowOffset.value * 7.0;
                      return Transform.translate(
                        offset: Offset(shift, isBottomRight ? shift : -shift),
                        child: child,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.pinkAccent,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.pinkAccent.withValues(alpha: 0.45),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isBottomRight) ...[
                            const Text(
                              'Tap ••• here',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.north_east_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ] else ...[
                            const Text(
                              'Tap ••• / Safari icon',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.south_east_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayStepLine extends StatelessWidget {
  final String number;
  final String text;

  const _OverlayStepLine({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.pinkAccent,
            shape: BoxShape.circle,
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

/// Stage 2 (Banner): Non-intrusive floating prompt shown in iOS Safari until
/// installed or dismissed into SharedPreferences.
class IosSafariInstallBanner extends StatelessWidget {
  final VoidCallback onInstallTap;
  final VoidCallback onDismissTap;

  const IosSafariInstallBanner({
    super.key,
    required this.onInstallTap,
    required this.onDismissTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      elevation: 10,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(18),
      color: isDark ? const Color(0xFF231D29) : Colors.white,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.pinkAccent.withValues(alpha: 0.35),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 38,
                height: 38,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.pinkAccent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.favorite_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Install In Love',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'Add to Home Screen for notifications',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: onDismissTap,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Later',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: onInstallTap,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.pinkAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Install App',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stage 2 (Bottom Sheet + Pulsing Share Pointer): Opens a tailored 3-step
/// visual guide for iOS Safari with a pulsing downward arrow near the bottom center.
Future<void> showIosSafariInstallSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const IosSafariInstallSheetContent(),
  );
}

class IosSafariInstallSheetContent extends StatelessWidget {
  const IosSafariInstallSheetContent({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final maxCardHeight = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxCardHeight),
                  child: Material(
                    color: isDark ? const Color(0xFF1F1C26) : Colors.white,
                    elevation: 16,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.pinkAccent.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.install_mobile_rounded,
                                  color: Colors.pinkAccent,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Install In Love on iPhone',
                                      style:
                                          theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      'Follow these 3 quick steps in Safari',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.close, size: 20),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Flexible(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _SafariGuideStepTile(
                                    stepNumber: 1,
                                    icon: Icons.ios_share,
                                    title: 'Tap the Share icon',
                                    description:
                                        "Look for the square with an upward arrow in Safari's bottom toolbar.",
                                  ),
                                  SizedBox(height: 10),
                                  _SafariGuideStepTile(
                                    stepNumber: 2,
                                    icon: Icons.add_box_outlined,
                                    title: 'Tap "Add to Home Screen"',
                                    description:
                                        'Scroll down in the Share menu and select Add to Home Screen (+).',
                                  ),
                                  SizedBox(height: 10),
                                  _SafariGuideStepTile(
                                    stepNumber: 3,
                                    icon: Icons.check_circle_outline_rounded,
                                    title: 'Tap "Add"',
                                    description:
                                        'Tap Add in the top-right corner to place In Love on your Home Screen.',
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: () => Navigator.of(context).pop(),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.pinkAccent,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'Got it',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const PulsingSafariShareArrow(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SafariGuideStepTile extends StatelessWidget {
  final int stepNumber;
  final IconData icon;
  final String title;
  final String description;

  const _SafariGuideStepTile({
    required this.stepNumber,
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.pinkAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: Colors.pinkAccent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$stepNumber. $title',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.32,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsing downward indicator near the bottom center pointing directly toward
/// Safari's Share toolbar icon.
class PulsingSafariShareArrow extends StatefulWidget {
  const PulsingSafariShareArrow({super.key});

  @override
  State<PulsingSafariShareArrow> createState() =>
      _PulsingSafariShareArrowState();
}

class _PulsingSafariShareArrowState extends State<PulsingSafariShareArrow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final offset = _pulse.value * 6.0;
        final scale = 0.96 + (_pulse.value * 0.08);
        return Transform.translate(
          offset: Offset(0, offset),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.pinkAccent,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.pinkAccent.withValues(alpha: 0.45),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.ios_share, color: Colors.white, size: 15),
                SizedBox(width: 6),
                Text(
                  'Tap Share button below',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.keyboard_double_arrow_down_rounded,
            color: Colors.pinkAccent,
            size: 28,
          ),
        ],
      ),
    );
  }
}
