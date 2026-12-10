import 'package:flutter/material.dart';

/// Photorealistic Crystal-Clear 3D Glass Water Droplets Screen Overlay Widget.
/// Renders crisp, dense water droplets and condensation beads with 100% transparent background glass.
/// All UI text, avatars, buttons, and nav bars underneath remain 100% crisp, sharp, and vibrant (0% fog).
/// Wrapped in [IgnorePointer] and [RepaintBoundary] so touches pass through 100% uninterrupted for 60fps performance.
class WaterDropletOverlay extends StatelessWidget {
  final bool isEnabled;

  const WaterDropletOverlay({
    super.key,
    this.isEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!isEnabled) return const SizedBox.shrink();

    return IgnorePointer(
      ignoring: true,
      child: RepaintBoundary(
        child: Image.asset(
          'assets/images/water_droplets_texture.png',
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}
