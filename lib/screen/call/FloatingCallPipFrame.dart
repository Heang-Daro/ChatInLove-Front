import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Shared draggable in-app floating shell with smooth magnetic edge snapping
/// and safe-area clamping.
/// Display states supported by [FloatingCallPipShell].
enum FloatingCallPipState {
  /// Full floating mini call card anchored to the left or right edge.
  expandedCard,

  /// Compact 130x32 pill snapped to the top-center camera cutout area.
  cameraPill,
}

/// Draggable, edge-snapping in-app Picture-in-Picture container that supports
/// both [FloatingCallPipState.expandedCard] and [FloatingCallPipState.cameraPill]
/// with smooth drag-and-snap physics within `MediaQuery.paddingOf(context)`.
class FloatingCallPipShell extends StatefulWidget {
  static const double cameraPillWidth = 130;
  static const double cameraPillHeight = 32;
  static const double cameraPillRadius = 20;
  static const double expandedCardRadius = 22;
  static const double cameraCutoutSnapThresholdOffset = 30;

  final double cardWidth;
  final double cardHeight;
  final String statusLabel;
  final FloatingCallPipState initialState;
  final VoidCallback onExpand;
  final VoidCallback? onSystemPip;
  final ValueChanged<FloatingCallPipState>? onStateChanged;
  final Widget Function(BuildContext context, VoidCallback minimizeToPill)?
      cardBuilder;
  final Widget? child;

  const FloatingCallPipShell({
    super.key,
    this.cardWidth = 154,
    this.cardHeight = 208,
    this.statusLabel = '',
    this.initialState = FloatingCallPipState.expandedCard,
    required this.onExpand,
    this.onSystemPip,
    this.onStateChanged,
    this.cardBuilder,
    this.child,
  }) : assert(cardBuilder != null || child != null);

  @override
  State<FloatingCallPipShell> createState() => _FloatingCallPipShellState();
}

class _FloatingCallPipShellState extends State<FloatingCallPipShell> {
  static const double _margin = 12;

  bool _snapRight = true;
  late FloatingCallPipState _viewState = widget.initialState;
  double? _top;
  double? _lastExpandedTop;
  double? _dragStartTop;
  Offset? _dragOffset;

  void _minimizeToPill() {
    if (_viewState == FloatingCallPipState.cameraPill) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_top != null) {
        _lastExpandedTop = _top;
      }
      _viewState = FloatingCallPipState.cameraPill;
      _dragOffset = null;
    });
    widget.onStateChanged?.call(_viewState);
  }

  void _expandFromPill() {
    if (_viewState == FloatingCallPipState.expandedCard) return;
    HapticFeedback.selectionClick();
    setState(() {
      _viewState = FloatingCallPipState.expandedCard;
      _top = _lastExpandedTop ?? _top;
      _dragOffset = null;
    });
    widget.onStateChanged?.call(_viewState);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final snapThresholdY =
        pad.top + FloatingCallPipShell.cameraCutoutSnapThresholdOffset;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isPill = _viewState == FloatingCallPipState.cameraPill;
        final isDragging = _dragOffset != null;
        final activeWidth = isPill
            ? FloatingCallPipShell.cameraPillWidth
            : widget.cardWidth;
        final activeHeight = isPill
            ? FloatingCallPipShell.cameraPillHeight
            : widget.cardHeight;

        final minX = math.max(_margin, pad.left + 4);
        final minY = pad.top + 4;

        final cardMaxX = math.max(
          minX,
          constraints.maxWidth -
              widget.cardWidth -
              math.max(_margin, pad.right + 4),
        );
        final cardMaxY = math.max(
          minY,
          constraints.maxHeight -
              widget.cardHeight -
              math.max(12.0, pad.bottom + 8),
        );
        final activeMaxX = math.max(
          minX,
          constraints.maxWidth - activeWidth - math.max(_margin, pad.right + 4),
        );
        final activeMaxY = math.max(
          minY,
          constraints.maxHeight -
              activeHeight -
              math.max(12.0, pad.bottom + 8),
        );

        final defaultExpandedTop = (pad.top + 64)
            .clamp(minY, cardMaxY)
            .toDouble();
        final restExpandedTop = (_top ?? defaultExpandedTop)
            .clamp(minY, cardMaxY)
            .toDouble();
        final expandedSnapped = Offset(
          _snapRight ? cardMaxX : minX,
          restExpandedTop,
        );

        final pillLeft = ((constraints.maxWidth - activeWidth) / 2)
            .clamp(minX, activeMaxX)
            .toDouble();
        final pillTop = minY.clamp(minY, activeMaxY).toDouble();
        final pillSnapped = Offset(pillLeft, pillTop);

        final snapped = isPill ? pillSnapped : expandedSnapped;
        final pos = _dragOffset ?? snapped;
        final cardContent =
            widget.cardBuilder?.call(context, _minimizeToPill) ?? widget.child!;

        return Stack(
          children: [
            AnimatedPositioned(
              duration: isDragging
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              width: activeWidth,
              height: activeHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: isPill ? _expandFromPill : widget.onExpand,
                onLongPress: isPill ? null : widget.onSystemPip,
                onPanStart: (_) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _dragOffset = snapped;
                    _dragStartTop = isPill ? _lastExpandedTop : restExpandedTop;
                  });
                },
                onPanUpdate: (details) {
                  final cur = _dragOffset ?? snapped;
                  setState(() {
                    _dragOffset = Offset(
                      (cur.dx + details.delta.dx)
                          .clamp(minX, activeMaxX)
                          .toDouble(),
                      (cur.dy + details.delta.dy)
                          .clamp(minY, activeMaxY)
                          .toDouble(),
                    );
                  });
                },
                onPanEnd: (_) {
                  final current = _dragOffset ?? snapped;
                  final shouldSnapToCameraPill = current.dy <= snapThresholdY;
                  final nextState = shouldSnapToCameraPill
                      ? FloatingCallPipState.cameraPill
                      : FloatingCallPipState.expandedCard;
                  final didChangeState = nextState != _viewState;

                  setState(() {
                    if (shouldSnapToCameraPill) {
                      final candidate = _dragStartTop;
                      if (candidate != null && candidate > snapThresholdY) {
                        _lastExpandedTop = candidate;
                      }
                      _viewState = FloatingCallPipState.cameraPill;
                    } else {
                      _snapRight =
                          current.dx + activeWidth / 2 >
                          constraints.maxWidth / 2;
                      _top = current.dy.clamp(minY, cardMaxY).toDouble();
                      _lastExpandedTop = _top;
                      _viewState = FloatingCallPipState.expandedCard;
                    }
                    _dragOffset = null;
                    _dragStartTop = null;
                  });

                  if (didChangeState) {
                    widget.onStateChanged?.call(nextState);
                  }
                },
                child: AnimatedContainer(
                  duration: isDragging
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: activeWidth,
                  height: activeHeight,
                  decoration: BoxDecoration(
                    color: isPill
                        ? const Color(0xFF101216)
                        : const Color(0xFF18191C),
                    borderRadius: BorderRadius.circular(
                      isPill
                          ? FloatingCallPipShell.cameraPillRadius
                          : FloatingCallPipShell.expandedCardRadius,
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: isPill ? 0.22 : 0.14),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isPill ? 0.58 : 0.7,
                        ),
                        blurRadius: isPill ? 12 : 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: isPill
                        ? KeyedSubtree(
                            key: const ValueKey('floating_call_camera_pill'),
                            child: _CameraCutoutPill(
                              statusLabel: widget.statusLabel,
                            ),
                          )
                        : KeyedSubtree(
                            key: const ValueKey('floating_call_expanded_card'),
                            child: OverflowBox(
                              minWidth: widget.cardWidth,
                              maxWidth: widget.cardWidth,
                              minHeight: widget.cardHeight,
                              maxHeight: widget.cardHeight,
                              alignment: Alignment.topCenter,
                              child: cardContent,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CameraCutoutPill extends StatelessWidget {
  final String statusLabel;

  const _CameraCutoutPill({required this.statusLabel});

  @override
  Widget build(BuildContext context) {
    final label = statusLabel.trim().isEmpty ? 'On call' : statusLabel.trim();

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const _PulsingLiveDot(),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PulsingLiveDot extends StatefulWidget {
  const _PulsingLiveDot();

  @override
  State<_PulsingLiveDot> createState() => _PulsingLiveDotState();
}

class _PulsingLiveDotState extends State<_PulsingLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return SizedBox(
          width: 12,
          height: 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 8 + (4 * t),
                height: 8 + (4 * t),
                decoration: BoxDecoration(
                  color: const Color(0xFF4CD964).withValues(alpha: 0.35 * (1 - t * 0.45)),
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFF4CD964),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Shared responsive PiP card used for both Android System PiP and the
/// in-app floating call bubble.
class FloatingCallCardLayout extends StatelessWidget {
  final String title;
  final String statusLabel;
  final bool muted;
  final bool hasLocalVideo;
  final RTCVideoRenderer localRenderer;
  final Widget background;
  final bool isSystemPip;
  final VoidCallback? onExpand;
  final VoidCallback? onMinimizeToPill;
  final VoidCallback? onToggleMute;
  final VoidCallback? onHangup;

  const FloatingCallCardLayout({
    super.key,
    required this.title,
    required this.statusLabel,
    required this.muted,
    required this.hasLocalVideo,
    required this.localRenderer,
    required this.background,
    this.isSystemPip = false,
    this.onExpand,
    this.onMinimizeToPill,
    this.onToggleMute,
    this.onHangup,
  });

  @override
  Widget build(BuildContext context) {
    final radius = isSystemPip ? 0.0 : 22.0;

    return Material(
      color: const Color(0xFF18191C),
      elevation: isSystemPip ? 0 : 12,
      shadowColor: Colors.black.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF18191C),
          borderRadius: BorderRadius.circular(radius),
          border: isSystemPip
              ? null
              : Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 1.1,
                ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTightHeight = constraints.maxHeight < 135;
            final showActions =
                !isSystemPip && onExpand != null && onHangup != null;
            final showQuickMinimize = !isSystemPip && onMinimizeToPill != null;

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Background video or avatar stage
                background,

                // 2. Top-left live status/timer pill
                Positioned(
                  top: 8,
                  left: 8,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(
                        60.0,
                        constraints.maxWidth -
                            (showQuickMinimize
                                ? 44.0
                                : (hasLocalVideo ? 56.0 : 16.0)),
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4CD964),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          if (muted && isSystemPip) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.mic_off_rounded,
                              color: Color(0xFFEF4444),
                              size: 11,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. Top-right quick minimize button (collapses card to camera pill)
                if (showQuickMinimize)
                  Positioned(
                    top: 7,
                    right: 7,
                    child: Tooltip(
                      message: 'Minimize',
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.52),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onMinimizeToPill,
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.8,
                              ),
                            ),
                            child: const Icon(
                              Icons.remove_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // 4. Top-right mini local camera preview (shifted below quick-minimize button)
                if (hasLocalVideo && !isTightHeight)
                  Positioned(
                    top: showQuickMinimize ? 38 : 8,
                    right: 8,
                    width: (constraints.maxWidth * 0.26).clamp(32.0, 44.0),
                    height: (constraints.maxHeight * 0.28).clamp(44.0, 62.0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.32),
                            width: 1,
                          ),
                        ),
                        child: RTCVideoView(
                          localRenderer,
                          mirror: true,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        ),
                      ),
                    ),
                  ),

                // 5. Bottom scrim + title + action dock (no collisions!)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      isTightHeight ? 12 : 22,
                      8,
                      showActions ? 8 : 7,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.84),
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isTightHeight) ...[
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (showActions) const SizedBox(height: 6),
                        ],
                        if (showActions)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              if (onToggleMute != null)
                                _PipActionCircle(
                                  icon: muted
                                      ? Icons.mic_off_rounded
                                      : Icons.mic_rounded,
                                  backgroundColor: muted
                                      ? const Color(0xFFEF4444)
                                      : Colors.white.withValues(alpha: 0.2),
                                  tooltip: muted ? 'Unmute' : 'Mute',
                                  onTap: onToggleMute!,
                                ),
                              _PipActionCircle(
                                icon: Icons.open_in_full_rounded,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.2,
                                ),
                                tooltip: 'Expand',
                                onTap: onExpand!,
                              ),
                              _PipActionCircle(
                                icon: Icons.call_end_rounded,
                                backgroundColor: const Color(0xFFEF4444),
                                tooltip: 'End call',
                                onTap: onHangup!,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PipActionCircle extends StatelessWidget {
  final IconData icon;
  final Color backgroundColor;
  final String tooltip;
  final VoidCallback onTap;

  const _PipActionCircle({
    required this.icon,
    required this.backgroundColor,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, color: Colors.white, size: 17),
          ),
        ),
      ),
    );
  }
}
