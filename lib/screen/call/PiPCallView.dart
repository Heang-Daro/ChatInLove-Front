import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:love_in_chat/service/CallOverlayController.dart';
import 'package:love_in_chat/service/SystemPipService.dart';

/// Root-level isolation host placed in `MaterialApp.builder`.
///
/// Whenever native OS Picture-in-Picture is active (`SystemPipService.isInPipModeNotifier`)
/// AND an active call has registered its isolated builder (`CallOverlayController.pipCallBuilderNotifier`),
/// the entire app navigator (chat list, chat screen, AppBar, BottomNav) is moved
/// `Offstage` (staying mounted for live WebRTC state without painting) while
/// only [PiPCallView] fills the OS PiP window.
class RootPipCallHost extends StatelessWidget {
  final Widget child;

  const RootPipCallHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SystemPipService.isInPipModeNotifier,
      builder: (context, inPip, _) {
        return ValueListenableBuilder<WidgetBuilder?>(
          valueListenable: CallOverlayController.pipCallBuilderNotifier,
          builder: (context, pipBuilder, _) {
            final showPipOnly = inPip && pipBuilder != null;
            return Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: showPipOnly,
                  child: child,
                ),
                if (showPipOnly)
                  Positioned.fill(
                    key: const Key('root_pip_call_overlay'),
                    child: ValueListenableBuilder<int>(
                      valueListenable:
                          CallOverlayController.pipRevisionNotifier,
                      builder: (ctx, _, _) => pipBuilder(ctx),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Dedicated call-only view rendered edge-to-edge inside OS Picture-in-Picture.
///
/// Shows only the remote video feed (or radial caller/group avatar), live
/// call status badge, muted indicator, caller/group title, and an optional
/// local camera preview corner — zero app chrome, zero AppBar, zero chat UI.
class PiPCallView extends StatelessWidget {
  final String title;
  final String statusLabel;
  final bool muted;
  final Widget background;
  final bool hasLocalVideo;
  final RTCVideoRenderer? localRenderer;
  final String? badgeText;

  const PiPCallView({
    super.key,
    required this.title,
    required this.statusLabel,
    required this.muted,
    required this.background,
    this.hasLocalVideo = false,
    this.localRenderer,
    this.badgeText,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0D090C),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 180.0;
          final compact = width < 145;
          final showLocal =
              hasLocalVideo &&
              localRenderer != null &&
              localRenderer!.srcObject != null &&
              width >= 100;
          final insetW = (width * 0.27).clamp(32.0, 56.0);
          final insetH = insetW * 1.32;

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: background),

              // Top scrim for crisp live status contrast.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: compact ? 38 : 46,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xA6000000),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom scrim for legible caller/group name.
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: compact ? 42 : 52,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Color(0xCC000000),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),

              // Top-left live status badge + optional participant count.
              Positioned(
                top: 8,
                left: 8,
                right: showLocal ? insetW + 14 : (muted ? 36 : 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 6 : 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: muted
                                  ? const Color(0xFFFF5252)
                                  : const Color(0xFF4CD964),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: compact ? 10 : 11,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (badgeText != null &&
                        badgeText!.isNotEmpty &&
                        !compact) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.52),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badgeText!,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Top-right mute pill (when local PiP inset isn't occupying top-right).
              if (muted && !showLocal)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE53935).withValues(alpha: 0.88),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.mic_off_rounded,
                      color: Colors.white,
                      size: 12,
                    ),
                  ),
                ),

              // Local camera inset in video calls.
              if (showLocal)
                Positioned(
                  top: 8,
                  right: 8,
                  width: insetW,
                  height: insetH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F161D),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: RTCVideoView(
                              localRenderer!,
                              mirror: true,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            ),
                          ),
                        ),
                      ),
                      if (muted)
                        Positioned(
                          right: 3,
                          bottom: 3,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Color(0xFFE53935),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.mic_off_rounded,
                              color: Colors.white,
                              size: 9,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // Bottom caller / group name.
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 11.5 : 13,
                    fontWeight: FontWeight.w700,
                    shadows: const [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
