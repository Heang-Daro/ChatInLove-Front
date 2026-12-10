import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../provider/LanguageProvider.dart';
import '../ChatAppearanceService.dart';
import 'app_background_style.dart';

/// Concrete Strategy: Custom Wallpaper Color Style.
class CustomColorBackgroundStyle extends AppBackgroundStyle {
  @override
  String get id => 'custom_color';

  @override
  bool get requiresColorPicker => true;

  @override
  String title(BuildContext context) {
    return context.read<LanguageProvider>().tr('custom_color_bg');
  }

  @override
  String subtitle(BuildContext context) {
    return 'Use custom wallpaper color choice';
  }

  @override
  Widget buildThumbnail(BuildContext context) {
    return ValueListenableBuilder<Color>(
      valueListenable: ChatAppearanceService.backgroundColor,
      builder: (context, activeColor, _) {
        return Container(
          color: activeColor,
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.color_lens_rounded,
              color: Colors.purpleAccent,
              size: 16,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget buildBackgroundLayer(BuildContext context, {Color? customColor}) {
    final color = customColor ?? ChatAppearanceService.backgroundColor.value;
    return Container(color: color);
  }
}
