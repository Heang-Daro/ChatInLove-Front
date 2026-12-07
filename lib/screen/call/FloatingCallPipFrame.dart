import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Shared draggable in-app floating shell with smooth magnetic edge snapping
/// and safe-area clamping.
class FloatingCallPipShell extends StatefulWidget {
  final double cardWidth;
  final double cardHeight;
  final VoidCallback onExpand;
  final VoidCallback? onSystemPip;
  final Widget child;

  const FloatingCallPipShell({
    super.key,
    this.cardWidth = 154,
    this.cardHeight = 208,
    required this.onExpand,
    this.onSystemPip,
    required this.child,
  });

  @override
  State<FloatingCallPipShell> createState() => _FloatingCallPipShellState();
}

class _FloatingCallPipShellState extends State<FloatingCallPipShell> {
  static const double _margin = 12;

  bool _snapRight = true;
  double? _top;
  Offset? _dragOffset;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final minX = _margin;
        final maxX = math.max(minX, constraints.maxWidth - widget.cardWidth - _margin);
        final minY = pad.top + 12;
        final maxY = math.max(
          minY,
          constraints.maxHeight - widget.cardHeight - pad.bottom - 16,
        );

        final restTop = (_top ?? (pad.top + 18)).clamp(minY, maxY).toDouble();
        final snapped = Offset(_snapRight ? maxX : minX, restTop);
        final pos = _dragOffset ?? snapped;
        final isDragging = _dragOffset != null;

        return Stack(
          children: [
            AnimatedPositioned(
              duration: isDragging
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              width: widget.cardWidth,
              height: widget.cardHeight,
              child: GestureDetector(
                onTap: widget.onExpand,
                onLongPress: widget.onSystemPip,
                onPanStart: (_) {
                  HapticFeedback.selectionClick();
                  setState(() => _dragOffset = snapped);
                },
                onPanUpdate: (details) {
                  final cur = _dragOffset ?? snapped;
                  setState(() {
                    _dragOffset = Offset(
                      (cur.dx + details.delta.dx).clamp(minX, maxX).toDouble(),
                      (cur.dy + details.delta.dy).clamp(minY, maxY).toDouble(),
                    );
                  });
                },
                onPanEnd: (_) {
                  final current = _dragOffset ?? snapped;
                  setState(() {
                    _snapRight =
                        current.dx + widget.cardWidth / 2 >
                        constraints.maxWidth / 2;
                    _top = current.dy.clamp(minY, maxY).toDouble();
                    _dragOffset = null;
                  });
                },
                child: widget.child,
              ),
            ),
          ],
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
                        constraints.maxWidth - (hasLocalVideo ? 56.0 : 16.0),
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

                // 3. Top-right mini local camera preview
                if (hasLocalVideo && !isTightHeight)
                  Positioned(
                    top: 8,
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

                // 4. Bottom scrim + title + action dock (no collisions!)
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
