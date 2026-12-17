import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import 'web_safe_area_stub.dart'
    if (dart.library.js_interop) 'web_safe_area_web.dart' as platform_safe_area;

/// Bridges CSS `env(safe-area-inset-*)` values into Flutter's [MediaQuery]
/// on Flutter Web (e.g. iOS standalone PWA with `viewport-fit=cover` +
/// `black-translucent`), where the web engine otherwise reports zero insets.
class WebSafeAreaMediaQuery extends StatefulWidget {
  final Widget child;

  const WebSafeAreaMediaQuery({super.key, required this.child});

  @override
  State<WebSafeAreaMediaQuery> createState() => _WebSafeAreaMediaQueryState();
}

class _WebSafeAreaMediaQueryState extends State<WebSafeAreaMediaQuery>
    with WidgetsBindingObserver {
  EdgeInsets _insets = EdgeInsets.zero;

  Timer? _settleTimer;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WidgetsBinding.instance.addObserver(this);
      _refreshInsets();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshInsets();
      });
      _settleTimer = Timer(const Duration(milliseconds: 250), () {
        if (mounted) _refreshInsets();
      });
    }
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    if (kIsWeb) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    _refreshInsets();
  }

  void _refreshInsets() {
    final next = platform_safe_area.readPlatformWebSafeAreaInsets();
    if (next != _insets && mounted) {
      setState(() => _insets = next);
    } else {
      _insets = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _insets == EdgeInsets.zero) {
      return widget.child;
    }
    final data = MediaQuery.of(context);
    final mergedViewPadding = EdgeInsets.fromLTRB(
      math.max(data.viewPadding.left, _insets.left),
      math.max(data.viewPadding.top, _insets.top),
      math.max(data.viewPadding.right, _insets.right),
      math.max(data.viewPadding.bottom, _insets.bottom),
    );
    final mergedPadding = EdgeInsets.fromLTRB(
      math.max(data.padding.left, _insets.left),
      math.max(data.padding.top, _insets.top),
      math.max(data.padding.right, _insets.right),
      math.max(data.padding.bottom, math.max(0.0, _insets.bottom - data.viewInsets.bottom)),
    );
    return MediaQuery(
      data: data.copyWith(
        padding: mergedPadding,
        viewPadding: mergedViewPadding,
      ),
      child: widget.child,
    );
  }
}
