import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class PickedWebFile {
  final String name;
  final Uint8List bytes;

  const PickedWebFile({required this.name, required this.bytes});
}

/// Opens the native browser / iOS PWA file picker (`<input type="file">`) and
/// reads the selected file bytes cleanly without `dart:io`.
Future<PickedWebFile?> pickWebFile() async {
  final completer = Completer<PickedWebFile?>();
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.multiple = false;
  input.style.display = 'none';
  web.document.body?.appendChild(input);

  bool settled = false;
  late final JSFunction onChangeJs;
  late final JSFunction onCancelJs;
  late final JSFunction onFocusJs;

  void cleanup() {
    input.removeEventListener('change', onChangeJs);
    input.removeEventListener('cancel', onCancelJs);
    web.window.removeEventListener('focus', onFocusJs);
    try {
      input.remove();
    } catch (_) {}
  }

  onChangeJs = ((web.Event _) {
    if (settled) return;
    settled = true;
    final files = input.files;
    if (files == null || files.length == 0) {
      cleanup();
      completer.complete(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      cleanup();
      completer.complete(null);
      return;
    }
    file.arrayBuffer().toDart.then((JSArrayBuffer buffer) {
      cleanup();
      final bytes = buffer.toDart.asUint8List();
      final name = file.name.isNotEmpty ? file.name : 'file';
      completer.complete(PickedWebFile(name: name, bytes: bytes));
    }).catchError((_) {
      cleanup();
      completer.complete(null);
    });
  }).toJS;

  onCancelJs = ((web.Event _) {
    if (settled) return;
    settled = true;
    cleanup();
    completer.complete(null);
  }).toJS;

  // Older iOS Safari PWA versions do not fire `cancel` on `<input type="file">`;
  // detect focus returning to the window after picker dismissal without selection.
  onFocusJs = ((web.Event _) {
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (settled) return;
      final files = input.files;
      if (files == null || files.length == 0) {
        settled = true;
        cleanup();
        if (!completer.isCompleted) completer.complete(null);
      }
    });
  }).toJS;

  input.addEventListener('change', onChangeJs);
  input.addEventListener('cancel', onCancelJs);
  web.window.addEventListener('focus', onFocusJs);
  input.click();

  return completer.future;
}
