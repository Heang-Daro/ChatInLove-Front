import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Data model for an individual navigation item.
class NavItemData {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Widget? badge;

  const NavItemData({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badge,
  });
}

/// A custom, focusable, interactive Translucent Glass Bottom Navigation Bar supporting:
/// 1. Translucent frosted glass container refracting background content (chat list, wallpapers, water droplets).
/// 2. Real-time 1:1 fractional [pageOffset] lockstep positioning & drag scrubbing.
/// 3. Crisp white active pill indicator with solid pink active icons & text labels inside.
/// 4. D-Pad / Keyboard focus traversal and enter/space selection.
class FocusableSlideNavBar extends StatefulWidget {
  final int currentIndex;
  final double? pageOffset;
  final List<NavItemData> items;
  final ValueChanged<int> onChanged;
  final void Function(double fraction, double viewportWidth)? onScrubFraction;
  final Color? activeBottomBarColor;
  final Color? activeIconColor;

  const FocusableSlideNavBar({
    super.key,
    required this.currentIndex,
    this.pageOffset,
    required this.items,
    required this.onChanged,
    this.onScrubFraction,
    this.activeBottomBarColor,
    this.activeIconColor,
  });

  @override
  State<FocusableSlideNavBar> createState() => _FocusableSlideNavBarState();
}

class _FocusableSlideNavBarState extends State<FocusableSlideNavBar> {
  late List<FocusNode> _focusNodes;
  late int _focusedIndex;
  bool _isDragging = false;
  double? _dragFraction;

  @override
  void initState() {
    super.initState();
    _focusedIndex = widget.currentIndex.clamp(0, widget.items.length - 1);
    _focusNodes = List.generate(
      widget.items.length,
      (index) => FocusNode(debugLabel: 'NavItem_$index'),
    );
  }

  @override
  void didUpdateWidget(covariant FocusableSlideNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      setState(() {
        _focusedIndex = widget.currentIndex.clamp(0, widget.items.length - 1);
      });
    }

    if (widget.items.length != _focusNodes.length) {
      for (final node in _focusNodes) {
        node.dispose();
      }
      _focusNodes = List.generate(
        widget.items.length,
        (index) => FocusNode(debugLabel: 'NavItem_$index'),
      );
    }
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _updateFocusFromPosition(Offset localPosition, Size barSize) {
    if (barSize.width <= 0 || widget.items.isEmpty) return;

    final double dx = localPosition.dx.clamp(0.0, barSize.width);
    final double itemWidth = barSize.width / widget.items.length;
    final double fraction =
        (dx / itemWidth).clamp(0.0, (widget.items.length - 1).toDouble());
    final int newIndex = fraction.round().clamp(0, widget.items.length - 1);

    setState(() {
      _dragFraction = fraction;
    });

    if (widget.onScrubFraction != null) {
      widget.onScrubFraction!(fraction, barSize.width);
    }

    if (newIndex != _focusedIndex) {
      HapticFeedback.selectionClick();
      setState(() {
        _focusedIndex = newIndex;
      });
      if (!_focusNodes[newIndex].hasFocus) {
        _focusNodes[newIndex].requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color solidThemeColor = widget.activeBottomBarColor ?? colors.primary;
    final Color translucentBarBgColor = solidThemeColor.withValues(
      alpha: isDark ? 0.72 : 0.78,
    );

    final double activeOffset = _isDragging
        ? (_dragFraction ?? _focusedIndex.toDouble())
        : (widget.pageOffset ?? _focusedIndex.toDouble());

    final double clampedOffset =
        activeOffset.clamp(0.0, (widget.items.length - 1).toDouble());

    // Continuous fractional alignment X mapping: -1.0 (item 0) to 1.0 (last item)
    final double targetAlignX = widget.items.length > 1
        ? -1.0 + (clampedOffset * (2.0 / (widget.items.length - 1)))
        : 0.0;

    // Use instant alignment when scrolling or dragging so pill & page move in 1:1 lockstep
    final bool isLiveScrolling = widget.pageOffset != null &&
        (widget.pageOffset! - _focusedIndex.toDouble()).abs() > 0.001;

    final Duration alignDuration = (_isDragging || isLiveScrolling)
        ? Duration.zero
        : const Duration(milliseconds: 250);

    return Container(
      color: Colors.transparent,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final barSize = Size(constraints.maxWidth, 68);

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (details) {
                setState(() => _isDragging = true);
                _updateFocusFromPosition(details.localPosition, barSize);
              },
              onHorizontalDragUpdate: (details) {
                _updateFocusFromPosition(details.localPosition, barSize);
              },
              onHorizontalDragEnd: (details) {
                setState(() {
                  _isDragging = false;
                  _dragFraction = null;
                });
                widget.onChanged(_focusedIndex);
              },
              onHorizontalDragCancel: () {
                setState(() {
                  _isDragging = false;
                  _dragFraction = null;
                });
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(34),
                  boxShadow: [
                    BoxShadow(
                      color: solidThemeColor.withValues(
                        alpha: isDark ? 0.45 : 0.35,
                      ),
                      blurRadius: 18,
                      spreadRadius: 1,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(34),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: translucentBarBgColor,
                        borderRadius: BorderRadius.circular(34),
                        border: Border.all(
                          color: Colors.white
                              .withValues(alpha: isDark ? 0.30 : 0.52),
                          width: 1.2,
                        ),
                      ),
                      child: SizedBox(
                        height: 52,
                        child: Stack(
                          children: [
                            // 1. Crisp Pure White Active Pill Capsule (Encompassing Icon + Label)
                            AnimatedAlign(
                              duration: alignDuration,
                              curve: Curves.easeOutCubic,
                              alignment: Alignment(targetAlignX, 0.0),
                              child: FractionallySizedBox(
                                widthFactor: 1.0 / widget.items.length,
                                child: WaterDropletGlassPill(
                                  isDragging: _isDragging,
                                ),
                              ),
                            ),

                            // 2. Tab Items Overlay Row (Icon + Text Label Column)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                for (int i = 0;
                                    i < widget.items.length;
                                    i++)
                                  Expanded(
                                    child: _buildFocusableItem(
                                      index: i,
                                      item: widget.items[i],
                                      activeColor: solidThemeColor,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

  Widget _buildFocusableItem({
    required int index,
    required NavItemData item,
    required Color activeColor,
  }) {
    final isFocused = _focusedIndex == index;

    return Focus(
      focusNode: _focusNodes[index],
      onFocusChange: (hasFocus) {
        if (hasFocus && _focusedIndex != index) {
          setState(() {
            _focusedIndex = index;
          });
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.select) {
            widget.onChanged(index);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () {
          _focusNodes[index].requestFocus();
          setState(() => _focusedIndex = index);
          widget.onChanged(index);
        },
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: AnimatedScale(
            scale: isFocused ? 1.06 : 1.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Top Icon
                item.badge != null
                    ? Badge(
                        label: item.badge,
                        backgroundColor:
                            isFocused ? activeColor : Colors.white,
                        textColor: isFocused ? Colors.white : activeColor,
                        child: Icon(
                          isFocused ? item.activeIcon : item.icon,
                          color: isFocused ? activeColor : Colors.white,
                          size: 21,
                        ),
                      )
                    : Icon(
                        isFocused ? item.activeIcon : item.icon,
                        color: isFocused ? activeColor : Colors.white,
                        size: 21,
                      ),
                const SizedBox(height: 2),

                // Bottom Text Label
                Text(
                  item.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isFocused ? FontWeight.w800 : FontWeight.w500,
                    color: isFocused ? activeColor : Colors.white,
                    height: 1.3,
                    shadows: const [
                      Shadow(
                        offset: Offset(0, 1),
                        blurRadius: 2,
                        color: Color(0x33000000),
                      ),
                    ],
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

/// Crisp Pure White Active Pill Indicator.
class WaterDropletGlassPill extends StatelessWidget {
  final bool isDragging;

  const WaterDropletGlassPill({
    super.key,
    required this.isDragging,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: isDragging ? 1.06 : 1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      child: Container(
        height: 50,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 10,
              spreadRadius: 1,
              offset: const Offset(0, 3),
            ),
          ],
        ),
      ),
    );
  }
}
