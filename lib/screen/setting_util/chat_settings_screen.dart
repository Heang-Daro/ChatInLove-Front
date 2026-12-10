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
          // ── 1. Live Interactive Mockup Preview ────────────────────────────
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

          // ── 2. App & Chat List Background Styles (Horizontal Carousel) ────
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

          // ── 3. Dedicated 3D Liquid Glass Water Droplets Feature Switch ─────
          Divider(color: colors.outlineVariant.withValues(alpha: 0.3)),
          const SizedBox(height: 20),
          ValueListenableBuilder<bool>(
            valueListenable: ChatAppearanceService.isWaterDropletEnabled,
            builder: (context, enabled, _) {
              return Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
                child: SwitchListTile(
                  secondary: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.water_drop_rounded,
                      color: colors.primary,
                      size: 22,
                    ),
                  ),
                  title: Text(
                    lang.tr('water_droplets_effect'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      height: 1.3,
                    ),
                  ),
                  subtitle: Text(
                    lang.tr('water_droplets_effect_subtitle'),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  value: enabled,
                  activeTrackColor: colors.primary,
                  onChanged: (val) =>
                      ChatAppearanceService.toggleWaterDroplet(val),
                ),
              );
            },
          ),
          const SizedBox(height: 24),

          // ── 4. Chrome Color Customizer (AppBar, BottomBar & Icons) ────────
          Divider(color: colors.outlineVariant.withValues(alpha: 0.3)),
          const SizedBox(height: 20),
          Text(
            lang.tr('chrome_colors'),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Customize the colors of your top AppBar, BottomBar, and Navigation Icons.',
            style: TextStyle(color: colors.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 16),
          _ChromeColorCustomizer(lang: lang),
          const SizedBox(height: 24),

          // ── 5. Conversation Wallpaper Colors ──────────────────────────────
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
              ChatAppearanceService.resetChromeColorsToDefault();
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(
              lang.tr('reset_default'),
              style: const TextStyle(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Chrome Color Customizer Widget ───────────────────────────────────────────
class _ChromeColorCustomizer extends StatefulWidget {
  final LanguageProvider lang;

  const _ChromeColorCustomizer({required this.lang});

  @override
  State<_ChromeColorCustomizer> createState() => _ChromeColorCustomizerState();
}

class _ChromeColorCustomizerState extends State<_ChromeColorCustomizer> {
  int _selectedTargetTab = 0; // 0: AppBar, 1: BottomBar, 2: Icons

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Target Selector Pills
        Row(
          children: [
            _buildTabPill(
              label: widget.lang.tr('app_bar_color'),
              index: 0,
            ),
            const SizedBox(width: 8),
            _buildTabPill(
              label: widget.lang.tr('bottom_bar_color'),
              index: 1,
            ),
            const SizedBox(width: 8),
            _buildTabPill(
              label: widget.lang.tr('icon_color'),
              index: 2,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Color Swatches
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: _selectedTargetTab == 0
              ? ValueListenableBuilder<Color>(
                  key: const ValueKey('appbar_swatches'),
                  valueListenable: ChatAppearanceService.appBarColor,
                  builder: (context, activeColor, _) => _buildColorSwatches(
                    activeColor: activeColor,
                    onSelectColor: ChatAppearanceService.setAppBarColor,
                  ),
                )
              : _selectedTargetTab == 1
                  ? ValueListenableBuilder<Color>(
                      key: const ValueKey('bottombar_swatches'),
                      valueListenable: ChatAppearanceService.bottomBarColor,
                      builder: (context, activeColor, _) => _buildColorSwatches(
                        activeColor: activeColor,
                        onSelectColor: ChatAppearanceService.setBottomBarColor,
                      ),
                    )
                  : ValueListenableBuilder<Color>(
                      key: const ValueKey('icons_swatches'),
                      valueListenable: ChatAppearanceService.iconColor,
                      builder: (context, activeColor, _) => _buildColorSwatches(
                        activeColor: activeColor,
                        onSelectColor: ChatAppearanceService.setIconColor,
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildTabPill({required String label, required int index}) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSelected = _selectedTargetTab == index;

    return GestureDetector(
      onTap: () => setState(() => _selectedTargetTab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                  ? Colors.pinkAccent.withValues(alpha: 0.22)
                  : const Color(0xFFFCE8EF))
              : (isDark
                  ? colors.surfaceContainerHigh
                  : const Color(0xFFEEEEEE)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.pinkAccent : colors.onSurfaceVariant,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ),
    );
  }

  Widget _buildColorSwatches({
    required Color activeColor,
    required ValueChanged<Color> onSelectColor,
  }) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final color in ChatAppearanceService.availableColors)
          _ColorChoice(
            color: color,
            selected: color.toARGB32() == activeColor.toARGB32(),
            onTap: () => onSelectColor(color),
          ),
      ],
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
          width: 48,
          height: 48,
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
