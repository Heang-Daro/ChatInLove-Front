import 'dart:typed_data';

class PickedWebFile {
  final String name;
  final Uint8List bytes;

  const PickedWebFile({required this.name, required this.bytes});
}

Future<PickedWebFile?> pickWebFile() async => null;
