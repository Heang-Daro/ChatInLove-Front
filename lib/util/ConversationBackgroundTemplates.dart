import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum BackgroundPatternType {
  none,
  hearts,
  stars,
  waves,
  bubbles,
  sakura,
  dots,
}

class ConversationBackgroundOption {
  final String id;
  final String label;
  final List<Color> lightColors;
  final List<Color> darkColors;
  final BackgroundPatternType pattern;
  final Color patternLightColor;
  final Color patternDarkColor;

  const ConversationBackgroundOption({
    required this.id,
    required this.label,
    required this.lightColors,
    required this.darkColors,
    this.pattern = BackgroundPatternType.none,
    this.patternLightColor = const Color(0x22EC407A),
    this.patternDarkColor = const Color(0x26FFFFFF),
  });
}

class ConversationBackgroundTemplates {
  static const List<ConversationBackgroundOption> presets = [
    // App Illustrated Wallpaper Templates (Gradient + Pattern)
    ConversationBackgroundOption(
      id: 'template_hearts',
      label: 'Love Hearts',
      lightColors: [Color(0xFFFFEEF4), Color(0xFFFFD6E6)],
      darkColors: [Color(0xFF2E1220), Color(0xFF1D0D16)],
      pattern: BackgroundPatternType.hearts,
      patternLightColor: Color(0x24E91E63),
      patternDarkColor: Color(0x26F48FB1),
    ),
    ConversationBackgroundOption(
      id: 'template_sakura',
      label: 'Sakura',
      lightColors: [Color(0xFFFFF5F7), Color(0xFFFDE2E8)],
      darkColors: [Color(0xFF2B161E), Color(0xFF1A1015)],
      pattern: BackgroundPatternType.sakura,
      patternLightColor: Color(0x26EC407A),
      patternDarkColor: Color(0x24F8BBD0),
    ),
    ConversationBackgroundOption(
      id: 'template_stars',
      label: 'Starry Night',
      lightColors: [Color(0xFF241B4B), Color(0xFF161333)],
      darkColors: [Color(0xFF1B1438), Color(0xFF0E0B22)],
      pattern: BackgroundPatternType.stars,
      patternLightColor: Color(0x38FFD54F),
      patternDarkColor: Color(0x33FFE082),
    ),
    ConversationBackgroundOption(
      id: 'template_waves',
      label: 'Ocean Waves',
      lightColors: [Color(0xFFE1F5FE), Color(0xFFE0F7FA)],
      darkColors: [Color(0xFF0D2230), Color(0xFF0A2629)],
      pattern: BackgroundPatternType.waves,
      patternLightColor: Color(0x240288D1),
      patternDarkColor: Color(0x244FC3F7),
    ),
    ConversationBackgroundOption(
      id: 'template_bubbles',
      label: 'Dreamy',
      lightColors: [Color(0xFFF3E5F5), Color(0xFFFCE4EC)],
      darkColors: [Color(0xFF24152E), Color(0xFF1C1022)],
      pattern: BackgroundPatternType.bubbles,
      patternLightColor: Color(0x22AB47BC),
      patternDarkColor: Color(0x22CE93D8),
    ),
    ConversationBackgroundOption(
      id: 'template_minimal',
      label: 'Soft Dots',
      lightColors: [Color(0xFFF6F7FB), Color(0xFFEDEFF5)],
      darkColors: [Color(0xFF1B1D24), Color(0xFF14161B)],
      pattern: BackgroundPatternType.dots,
      patternLightColor: Color(0x225C6BC0),
      patternDarkColor: Color(0x229FA8DA),
    ),

    // Smooth Gradient Templates
    ConversationBackgroundOption(
      id: 'romantic_blush',
      label: 'Blush',
      lightColors: [Color(0xFFFFF0F5), Color(0xFFFFE0EC)],
      darkColors: [Color(0xFF2B121E), Color(0xFF1C0D14)],
    ),
    ConversationBackgroundOption(
      id: 'sunset_peach',
      label: 'Sunset',
      lightColors: [Color(0xFFFFF3E0), Color(0xFFFCE4EC)],
      darkColors: [Color(0xFF2B1B14), Color(0xFF24111B)],
    ),
    ConversationBackgroundOption(
      id: 'ocean_breeze',
      label: 'Ocean',
      lightColors: [Color(0xFFE3F2FD), Color(0xFFE0F7FA)],
      darkColors: [Color(0xFF0E2130), Color(0xFF0B2528)],
    ),
    ConversationBackgroundOption(
      id: 'lavender_mist',
      label: 'Lavender',
      lightColors: [Color(0xFFF3E5F5), Color(0xFFEDE7F6)],
      darkColors: [Color(0xFF22142B), Color(0xFF1A142E)],
    ),
    ConversationBackgroundOption(
      id: 'mint_garden',
      label: 'Mint',
      lightColors: [Color(0xFFE8F5E9), Color(0xFFE0F2F1)],
      darkColors: [Color(0xFF102418), Color(0xFF0D2421)],
    ),
    ConversationBackgroundOption(
      id: 'midnight_rose',
      label: 'Midnight',
      lightColors: [Color(0xFF2C1322), Color(0xFF171226)],
      darkColors: [Color(0xFF2C1322), Color(0xFF171226)],
    ),
  ];

  static const List<Color> colorSwatches = [
    Color(0xFFFFF0F5),
    Color(0xFFFCE4EC),
    Color(0xFFFFE0B2),
    Color(0xFFFFF9C4),
    Color(0xFFE8F5E9),
    Color(0xFFE0F7FA),
    Color(0xFFE3F2FD),
    Color(0xFFEDE7F6),
    Color(0xFFF3E5F5),
    Color(0xFFECEFF1),
    Color(0xFF2A1420),
    Color(0xFF151926),
  ];

  static String toHex(Color color) {
    final argb = color.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0');
    return '#${rgb.toUpperCase()}';
  }

  static String encodeLinearGradient(Color start, Color end) {
    return 'linear:${toHex(start)},${toHex(end)}';
  }

  static List<Color>? parseLinearGradient(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (!trimmed.toLowerCase().startsWith('linear:')) return null;
    final parts = trimmed.substring(7).split(',');
    if (parts.length < 2) return null;
    final parsed = parts.map(parseHexColor).whereType<Color>().toList();
    return parsed.length >= 2 ? parsed : null;
  }

  static ConversationBackgroundOption? findPreset(String? template) {
    if (template == null || template.trim().isEmpty) return null;
    final key = template.trim();
    for (final option in presets) {
      if (option.id == key) return option;
    }
    return null;
  }

  static Color? parseHexColor(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (!trimmed.startsWith('#')) return null;
    var hex = trimmed.substring(1);
    if (hex.length == 6) {
      hex = 'FF$hex';
    }
    if (hex.length != 8) return null;
    final value = int.tryParse(hex, radix: 16);
    if (value == null) return null;
    return Color(value);
  }

  static final RegExp _blurFragmentRegex = RegExp(
    r'#blur=([0-9]+(?:\.[0-9]+)?)$',
    caseSensitive: false,
  );

  static bool isImageUrl(String? template) {
    if (template == null) return false;
    final lower = template.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static ({String url, double blur})? parseImageSpec(String? raw) {
    if (!isImageUrl(raw)) return null;
    final trimmed = raw!.trim();
    final match = _blurFragmentRegex.firstMatch(trimmed);
    if (match == null) {
      return (url: trimmed, blur: 0.0);
    }
    final cleanUrl = trimmed.substring(0, match.start);
    final blur = (double.tryParse(match.group(1) ?? '0') ?? 0.0).clamp(
      0.0,
      24.0,
    );
    return (url: cleanUrl, blur: blur);
  }

  static String encodeImageSpec(String url, {double blur = 0.0}) {
    final trimmed = url.trim();
    final cleanUrl = trimmed.replaceFirst(_blurFragmentRegex, '');
    if (blur <= 0.5) return cleanUrl;
    return '$cleanUrl#blur=${blur.clamp(0.0, 24.0).round()}';
  }

  static String describe(String? template) {
    if (template == null || template.trim().isEmpty) return 'Default';
    final preset = findPreset(template);
    if (preset != null) return preset.label;
    if (parseLinearGradient(template) != null) return 'Custom Gradient';
    if (isImageUrl(template)) return 'Custom Photo';
    if (parseHexColor(template) != null) return 'Custom Color';
    return template.trim();
  }

  static BoxDecoration resolveDecoration({
    required String? template,
    required Color fallbackColor,
    required bool isDark,
  }) {
    final trimmed = template?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return BoxDecoration(
        color: isDark ? const Color(0xFF121212) : fallbackColor,
      );
    }

    final preset = findPreset(trimmed);
    if (preset != null) {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark ? preset.darkColors : preset.lightColors,
        ),
      );
    }

    final gradientColors = parseLinearGradient(trimmed);
    if (gradientColors != null) {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
      );
    }

    final hexColor = parseHexColor(trimmed);
    if (hexColor != null) {
      return BoxDecoration(color: hexColor);
    }

    final imageSpec = parseImageSpec(trimmed);
    if (imageSpec != null) {
      return BoxDecoration(
        color: isDark ? const Color(0xFF121212) : fallbackColor,
        image: DecorationImage(
          image: NetworkImage(imageSpec.url),
          fit: BoxFit.cover,
          colorFilter: ColorFilter.mode(
            Colors.black.withValues(alpha: isDark ? 0.42 : 0.16),
            BlendMode.darken,
          ),
        ),
      );
    }

    return BoxDecoration(
      color: isDark ? const Color(0xFF121212) : fallbackColor,
    );
  }
}

class ConversationBackgroundView extends StatelessWidget {
  final String? template;
  final Color fallbackColor;
  final bool isDark;
  final Widget child;

  const ConversationBackgroundView({
    super.key,
    required this.template,
    required this.fallbackColor,
    required this.isDark,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final preset = ConversationBackgroundTemplates.findPreset(template);
    final imageSpec = ConversationBackgroundTemplates.parseImageSpec(template);

    if (imageSpec != null) {
      final photoWidget = Image.network(
        imageSpec.url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
      return Container(
        color: isDark ? const Color(0xFF121212) : fallbackColor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: imageSpec.blur > 0.5
                  ? ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: imageSpec.blur,
                        sigmaY: imageSpec.blur,
                        tileMode: ui.TileMode.clamp,
                      ),
                      child: photoWidget,
                    )
                  : photoWidget,
            ),
            IgnorePointer(
              child: Container(
                color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.16),
              ),
            ),
            child,
          ],
        ),
      );
    }

    final decoration = ConversationBackgroundTemplates.resolveDecoration(
      template: template,
      fallbackColor: fallbackColor,
      isDark: isDark,
    );

    return Container(
      decoration: decoration,
      child: preset != null && preset.pattern != BackgroundPatternType.none
          ? Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _TemplatePatternPainter(
                        pattern: preset.pattern,
                        color: isDark
                            ? preset.patternDarkColor
                            : preset.patternLightColor,
                      ),
                    ),
                  ),
                ),
                child,
              ],
            )
          : child,
    );
  }
}

class _TemplatePatternPainter extends CustomPainter {
  final BackgroundPatternType pattern;
  final Color color;

  const _TemplatePatternPainter({
    required this.pattern,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    switch (pattern) {
      case BackgroundPatternType.none:
        return;
      case BackgroundPatternType.hearts:
        _paintTiled(canvas, size, 48, (cx, cy, idx) {
          _drawHeart(canvas, Offset(cx, cy), idx.isEven ? 11 : 8);
        });
        return;
      case BackgroundPatternType.sakura:
        _paintTiled(canvas, size, 52, (cx, cy, idx) {
          _drawFlower(canvas, Offset(cx, cy), idx.isEven ? 9 : 7);
        });
        return;
      case BackgroundPatternType.stars:
        _paintTiled(canvas, size, 46, (cx, cy, idx) {
          _drawSparkle(canvas, Offset(cx, cy), idx % 3 == 0 ? 7 : 4.5);
        });
        return;
      case BackgroundPatternType.bubbles:
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        _paintTiled(canvas, size, 54, (cx, cy, idx) {
          canvas.drawCircle(
            Offset(cx, cy),
            (idx % 3 + 1) * 5.5,
            paint,
          );
        });
        return;
      case BackgroundPatternType.dots:
        final paint = Paint()..color = color;
        _paintTiled(canvas, size, 26, (cx, cy, _) {
          canvas.drawCircle(Offset(cx, cy), 2.1, paint);
        });
        return;
      case BackgroundPatternType.waves:
        final paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6;
        const stepY = 38.0;
        for (double y = 14; y < size.height + stepY; y += stepY) {
          final path = Path()..moveTo(0, y);
          for (double x = 0; x <= size.width + 40; x += 40) {
            path.quadraticBezierTo(x + 10, y - 9, x + 20, y);
            path.quadraticBezierTo(x + 30, y + 9, x + 40, y);
          }
          canvas.drawPath(path, paint);
        }
        return;
    }
  }

  void _paintTiled(
    Canvas canvas,
    Size size,
    double spacing,
    void Function(double cx, double cy, int idx) drawItem,
  ) {
    int row = 0;
    int idx = 0;
    for (double y = spacing * 0.4; y < size.height + spacing; y += spacing) {
      final offsetX = (row.isOdd ? spacing * 0.5 : 0.0);
      for (double x = offsetX + spacing * 0.3;
          x < size.width + spacing;
          x += spacing) {
        drawItem(x, y, idx++);
      }
      row++;
    }
  }

  void _drawHeart(Canvas canvas, Offset center, double radius) {
    final paint = Paint()..color = color;
    final path = Path();
    path.moveTo(center.dx, center.dy + radius * 0.45);
    path.cubicTo(
      center.dx - radius * 1.2,
      center.dy - radius * 0.25,
      center.dx - radius * 0.55,
      center.dy - radius * 1.15,
      center.dx,
      center.dy - radius * 0.45,
    );
    path.cubicTo(
      center.dx + radius * 0.55,
      center.dy - radius * 1.15,
      center.dx + radius * 1.2,
      center.dy - radius * 0.25,
      center.dx,
      center.dy + radius * 0.45,
    );
    canvas.drawPath(path, paint);
  }

  void _drawFlower(Canvas canvas, Offset center, double radius) {
    final paint = Paint()..color = color;
    for (int i = 0; i < 5; i++) {
      final angle = (2 * math.pi / 5) * i;
      final petalOffset = Offset(
        center.dx + math.cos(angle) * radius * 0.55,
        center.dy + math.sin(angle) * radius * 0.55,
      );
      canvas.drawCircle(petalOffset, radius * 0.38, paint);
    }
  }

  void _drawSparkle(Canvas canvas, Offset center, double r) {
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TemplatePatternPainter oldDelegate) {
    return oldDelegate.pattern != pattern || oldDelegate.color != color;
  }
}
