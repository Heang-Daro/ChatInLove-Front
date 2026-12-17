import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

double _parseCssPx(String raw) {
  final cleaned = raw.trim().replaceAll('px', '');
  final v = double.tryParse(cleaned);
  return (v != null && v.isFinite && v > 0) ? v : 0.0;
}

EdgeInsets readPlatformWebSafeAreaInsets() {
  if (!kIsWeb) return EdgeInsets.zero;
  try {
    final root = web.document.documentElement;
    if (root == null) return EdgeInsets.zero;
    final style = web.window.getComputedStyle(root);
    final top = _parseCssPx(style.getPropertyValue('--sat'));
    final right = _parseCssPx(style.getPropertyValue('--sar'));
    final bottom = _parseCssPx(style.getPropertyValue('--sab'));
    final left = _parseCssPx(style.getPropertyValue('--sal'));
    return EdgeInsets.fromLTRB(left, top, right, bottom);
  } catch (_) {
    return EdgeInsets.zero;
  }
}
