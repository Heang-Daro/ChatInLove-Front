import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import '../../service/ChatAppearanceService.dart';
import '../../service/background/background_style_registry.dart';
import '../../util/AppBarStyle.dart';
import '../../widget/background/background_style_carousel_client.dart';
import '../../widget/background/live_app_preview_card.dart';

class ChatSettingsScreen extends StatelessWidget {
  const ChatSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final lang = context.watch<LanguageProvider>();

    return Scaffold(
      appBar: AppBarStyle.build(title: lang.tr('appearance_and_wallpapers')),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          // ── Live Interactive Mockup Preview ───────────────────────────────
          Text(
            lang.tr('live_preview'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: colors.onSurfaceVariant,
                  height: 1.35,
                ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<String>(
            valueListenable: ChatAppearanceService.homeBackgroundStyle,
            builder: (context, currentStyleId, _) {
              final activeStyle =
                  BackgroundStyleRegistry.findStyle(currentStyleId);
              return ValueListenableBuilder<Color>(
                valueListenable: ChatAppearanceService.backgroundColor,
                builder: (context, customColor, _) {
                  return LiveAppPreviewCard(
                    style: activeStyle,
                    customColor: customColor,
                  );
                },
              );
            },
          ),
          const SizedBox(height: 24),

          // ── App & Chat List Background Styles (Horizontal Carousel Client) ─
          Text(
            lang.tr('app_background_style'),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            lang.tr('appearance_and_wallpapers_subtitle'),
            style: TextStyle(color: colors.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 16),

          ValueListenableBuilder<String>(
            valueListenable: ChatAppearanceService.homeBackgroundStyle,
            builder: (context, currentStyleId, _) {
              return BackgroundStyleCarouselClient(
                selectedStyleId: currentStyleId,
                onStyleSelected: (newStyleId) =>
                    ChatAppearanceService.setHomeBackgroundStyle(newStyleId),
              );
            },
          ),
          const SizedBox(height: 24),

          // ── Conditionally Reveal Conversation Wallpaper Color Palette ──────
          ValueListenableBuilder<String>(
            valueListenable: ChatAppearanceService.homeBackgroundStyle,
            builder: (context, currentStyleId, _) {
              final activeStyle =
                  BackgroundStyleRegistry.findStyle(currentStyleId);
              final showColorPalette = activeStyle.requiresColorPicker;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(color: colors.outlineVariant.withValues(alpha: 0.3)),
                  const SizedBox(height: 20),
                  Text(
                    lang.tr('conversation_wallpaper'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    showColorPalette
                        ? 'Select a custom wallpaper color for your chat list and conversations.'
                        : 'Choose a wallpaper color for inside chat conversations.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ValueListenableBuilder<Color>(
                    valueListenable: ChatAppearanceService.backgroundColor,
                    builder: (context, selectedColor, _) => Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        for (final color
                            in ChatAppearanceService.availableColors)
                          _ColorChoice(
                            color: color,
                            selected:
                                color.toARGB32() == selectedColor.toARGB32(),
                            onTap: () =>
                                ChatAppearanceService.setBackgroundColor(color),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              );
            },
          ),

          OutlinedButton.icon(
            onPressed: () {
              ChatAppearanceService.setBackgroundColor(
                ChatAppearanceService.defaultBackground,
              );
              ChatAppearanceService.setHomeBackgroundStyle('animated_hearts');
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(
              'Reset to default',
              style: const TextStyle(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorChoice extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorChoice({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? Colors.pinkAccent : Colors.grey.shade400,
              width: selected ? 3 : 1,
            ),
          ),
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  color: color.computeLuminance() < 0.35
                      ? Colors.white
                      : Colors.pinkAccent,
                )
              : null,
        ),
      ),
    );
  }
}
