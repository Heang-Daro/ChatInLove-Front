import 'package:flutter/material.dart';

import '../../service/background/app_background_style.dart';
import '../../service/background/background_style_registry.dart';

/// Decoupled Client UI (Horizontal Swipeable Carousel for Background Styles).
class BackgroundStyleCarouselClient extends StatelessWidget {
  final String selectedStyleId;
  final ValueChanged<String> onStyleSelected;

  const BackgroundStyleCarouselClient({
    super.key,
    required this.selectedStyleId,
    required this.onStyleSelected,
  });

  @override
  Widget build(BuildContext context) {
    final styles = BackgroundStyleRegistry.styles;

    return SizedBox(
      height: 175,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        itemCount: styles.length,
        separatorBuilder: (context, index) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final style = styles[index];
          final isSelected = style.id == selectedStyleId;
          return _CarouselStyleCard(
            style: style,
            isSelected: isSelected,
            onTap: () => onStyleSelected(style.id),
          );
        },
      ),
    );
  }
}

class _CarouselStyleCard extends StatelessWidget {
  final AppBackgroundStyle style;
  final bool isSelected;
  final VoidCallback onTap;

  const _CarouselStyleCard({
    required this.style,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: 155,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isSelected
            ? Colors.pinkAccent.withValues(alpha: 0.1)
            : colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isSelected
              ? Colors.pinkAccent
              : colors.outlineVariant.withValues(alpha: 0.35),
          width: isSelected ? 2.2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? Colors.pinkAccent.withValues(alpha: 0.18)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: isSelected ? 12 : 6,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Thumbnail Box
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: style.buildThumbnail(context),
                        ),
                      ),
                      if (isSelected)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.pinkAccent,
                              size: 20,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Title & Subtitle
                Text(
                  style.title(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w700,
                    color: isSelected ? Colors.pinkAccent : colors.onSurface,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  style.subtitle(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
