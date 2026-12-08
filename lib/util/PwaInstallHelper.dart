import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../service/pwa_install_detector.dart';
import '../service/pwa_install_service.dart';
import '../widget/pwa_onboarding_overlay.dart';

Future<void> triggerPwaInstallFlow(
  BuildContext context, {
  VoidCallback? onInstalled,
}) async {
  final env = PwaInstallDetector.detect();
  if (!kIsWeb || env.isStandalone) return;

  if (env.isIos) {
    if (env.isInAppBrowser) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => IosInAppBrowserOverlay(
          environment: env,
          onDismiss: () => Navigator.of(ctx).pop(),
        ),
      );
      return;
    }
    await showIosSafariInstallSheet(context);
    return;
  }

  if (PwaInstallService.canNativeInstall) {
    final installed = await PwaInstallService.promptNativeInstall();
    if (!context.mounted) return;
    if (installed) {
      onInstalled?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('បានដំឡើងកម្មវិធីលើ Home Screen រួចរាល់!')),
      );
      return;
    }
  }

  if (!context.mounted) return;
  await showPwaInstallGuideDialog(context);
}

Future<void> showPwaInstallGuideDialog(BuildContext context) async {
  final env = PwaInstallDetector.detect();
  if (env.isIos) {
    await showIosSafariInstallSheet(context);
    return;
  }
  final platform = PwaInstallService.platform;
  final isIos = platform == 'ios';
  final steps = isIos
      ? const [
          (
            Icons.ios_share,
            '1. ចុចប៊ូតុង Share (□↑)',
            'ចុចរូបសញ្ញា Share នៅរបារខាងក្រោម (ឬខាងលើ) របស់ Safari។ បើបើកក្នុង Telegram/Messenger សូមចុច "Open in Safari" ជាមុនសិន។',
          ),
          (
            Icons.add_box_outlined,
            '2. រើស "Add to Home Screen"',
            'អូសបញ្ជីចុះក្រោម រួចចុចពាក្យ "Add to Home Screen"។',
          ),
          (
            Icons.check_circle_outline,
            '3. ចុច "Add" នៅជ្រុងខាងស្តាំលើ',
            'កម្មវិធី In Love នឹងលេចឡើងលើអេក្រង់ដើមដូច App ទូរស័ព្ទ!',
          ),
        ]
      : const [
          (
            Icons.more_vert,
            '1. ចុចម៉ឺនុយ Browser (⋮)',
            'ចុចសញ្ញាចុច 3 (⋮) នៅជ្រុងខាងស្តាំលើនៃ Chrome / Edge ឬរូប Install ក្នុងរបារអាសយដ្ឋាន។',
          ),
          (
            Icons.install_mobile,
            '2. រើស "Install app" ឬ "Add to Home screen"',
            'ចុចបញ្ជាក់ "Install" ដើម្បីដាក់ In Love លើអេក្រង់ដើម និងទទួល Notification រហ័ស។',
          ),
        ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.pinkAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.install_mobile, color: Colors.pinkAccent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isIos
                  ? 'ដាក់លើ Home Screen (iPhone)'
                  : 'ដំឡើងកម្មវិធី (Add to Home Screen)',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.pinkAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(step.$1, color: Colors.pinkAccent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.$2,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          step.$3,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          style: FilledButton.styleFrom(backgroundColor: Colors.pinkAccent),
          child: const Text('យល់ព្រម'),
        ),
      ],
    ),
  );
}

class PwaInstallBanner extends StatelessWidget {
  final VoidCallback? onDismiss;
  final VoidCallback? onInstalled;
  final bool asCard;

  const PwaInstallBanner({
    super.key,
    this.onDismiss,
    this.onInstalled,
    this.asCard = false,
  });

  @override
  Widget build(BuildContext context) {
    final env = PwaInstallDetector.detect();
    // iOS Safari & in-app browsers use the dedicated two-stage root overlay.
    if (!kIsWeb || env.isStandalone || env.isIos) {
      return const SizedBox.shrink();
    }

    final canOneTap = PwaInstallService.canNativeInstall;
    final content = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.pinkAccent.withValues(alpha: 0.16),
            Colors.pink.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: asCard ? BorderRadius.circular(16) : null,
        border: asCard
            ? Border.all(color: Colors.pinkAccent.withValues(alpha: 0.35))
            : Border(
                bottom: BorderSide(
                  color: Colors.pinkAccent.withValues(alpha: 0.25),
                ),
              ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.pinkAccent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.install_mobile_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'ដំឡើងកម្មវិធីលើ Home Screen',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  canOneTap
                      ? 'ចុច Install 1-ដង ដើម្បីប្រើដូច App និងទទួលសាររហ័ស'
                      : 'ចុចដើម្បីមើលវិធីដាក់លើអេក្រង់ដើម (iPhone / Android)',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () =>
                triggerPwaInstallFlow(context, onInstalled: onInstalled),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.pinkAccent,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              canOneTap ? 'Install' : 'វិធីដំឡើង',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDismiss,
              visualDensity: VisualDensity.compact,
              tooltip: 'បិទ',
            ),
        ],
      ),
    );

    return content;
  }
}
