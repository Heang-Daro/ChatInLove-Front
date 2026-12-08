import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

String? createMediaBlobUrl(Uint8List bytes, String mimeType) {
  final parts = <JSAny>[bytes.toJS].toJS;
  final blob = web.Blob(parts, web.BlobPropertyBag(type: mimeType));
  return web.URL.createObjectURL(blob);
}

void revokeMediaBlobUrl(String? url) {
  if (url == null || url.isEmpty) return;
  try {
    web.URL.revokeObjectURL(url);
  } catch (_) {}
}
