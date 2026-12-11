import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

void main() {
  const int width = 1080;
  const int height = 1920;

  // Initialize with 100% transparent pixels (alpha = 0)
  final Uint8List pixels = Uint8List(width * height * 4);
  final math.Random random = math.Random(1337);

  // Generate 320+ organic clear 3D glass water droplets & condensation beads
  final List<Droplet> droplets = [];
  for (int i = 0; i < 320; i++) {
    final double x = random.nextDouble() * width;
    final double y = random.nextDouble() * height;
    final double type = random.nextDouble();
    final double r;
    if (type < 0.72) {
      r = 2.0 + random.nextDouble() * 3.5; // Micro mist beads
    } else if (type < 0.93) {
      r = 5.5 + random.nextDouble() * 7.5; // Medium drops
    } else {
      r = 11.0 + random.nextDouble() * 10.0; // Large bulbous drops
    }
    droplets.add(Droplet(x, y, r));
  }

  // Render transparent 3D glass water droplets with refraction glints & rims
  for (final d in droplets) {
    final int minX = math.max(0, (d.x - d.r - 4).floor());
    final int maxX = math.min(width - 1, (d.x + d.r + 4).ceil());
    final int minY = math.max(0, (d.y - d.r - 4).floor());
    final int maxY = math.min(height - 1, (d.y + d.r + 4).ceil());

    for (int py = minY; py <= maxY; py++) {
      for (int px = minX; px <= maxX; px++) {
        final double dx = px - d.x;
        final double dy = py - d.y;
        final double dist = math.sqrt(dx * dx + dy * dy);

        if (dist <= d.r) {
          final double normDist = dist / d.r;
          final int index = (py * width + px) * 4;

          // 1. Top-Left Crisp Specular Highlight Glint Dot
          final double glintDx = px - (d.x - d.r * 0.35);
          final double glintDy = py - (d.y - d.r * 0.35);
          final double glintDist = math.sqrt(glintDx * glintDx + glintDy * glintDy);
          final double glintRadius = d.r * 0.30;

          if (glintDist < glintRadius) {
            final double glintAlpha = (1.0 - (glintDist / glintRadius)).clamp(0.0, 1.0);
            pixels[index] = 255;
            pixels[index + 1] = 255;
            pixels[index + 2] = 255;
            pixels[index + 3] = math.max(pixels[index + 3], (glintAlpha * 250).round());
            continue;
          }

          // 2. Top-Left Arc Highlight Glint
          if (normDist > 0.45 && normDist < 0.78 && dy < 0 && dx < 0) {
            pixels[index] = 255;
            pixels[index + 1] = 255;
            pixels[index + 2] = 255;
            pixels[index + 3] = math.max(pixels[index + 3], 140);
          }

          // 3. Bottom-Right Caustic Crescent Reflection
          final double causticDx = px - (d.x + d.r * 0.25);
          final double causticDy = py - (d.y + d.r * 0.25);
          final double causticDist = math.sqrt(causticDx * causticDx + causticDy * causticDy);

          if (causticDist > d.r * 0.48 && causticDist < d.r * 0.82 && dy > 0) {
            pixels[index] = 255;
            pixels[index + 1] = 255;
            pixels[index + 2] = 255;
            pixels[index + 3] = math.max(pixels[index + 3], 150);
            continue;
          }

          // 4. Outer Dark Specular Rim
          if (normDist > 0.80) {
            final double rimAlpha = ((normDist - 0.80) / 0.20).clamp(0.0, 1.0);
            pixels[index] = 20;
            pixels[index + 1] = 20;
            pixels[index + 2] = 30;
            pixels[index + 3] = math.max(pixels[index + 3], (rimAlpha * 140).round());
          }
        }
      }
    }
  }

  // Save as PNG
  final Uint8List pngBytes = encodePng(width, height, pixels);
  final File file = File('assets/images/water_droplets_texture.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(pngBytes);
  print('Saved photorealistic 3D glass texture to ${file.path} (${pngBytes.length} bytes)');
}

class Droplet {
  final double x;
  final double y;
  final double r;

  Droplet(this.x, this.y, this.r);
}

/// Simple PNG encoder for uncompressed RGBA pixel data
Uint8List encodePng(int width, int height, Uint8List rgba) {
  final List<int> png = [];

  // Signature
  png.addAll([137, 80, 78, 71, 13, 10, 26, 10]);

  // IHDR
  final ByteData ihdr = ByteData(13);
  ihdr.setUint32(0, width, Endian.big);
  ihdr.setUint32(4, height, Endian.big);
  ihdr.setUint8(8, 8); // bit depth
  ihdr.setUint8(9, 6); // color type RGBA
  ihdr.setUint8(10, 0); // compression
  ihdr.setUint8(11, 0); // filter
  ihdr.setUint8(12, 0); // interlace
  writeChunk(png, 'IHDR', ihdr.buffer.asUint8List());

  // IDAT (Uncompressed deflate block)
  final List<int> rawData = [];
  for (int y = 0; y < height; y++) {
    rawData.add(0); // Filter type None
    final int rowOffset = y * width * 4;
    rawData.addAll(rgba.sublist(rowOffset, rowOffset + width * 4));
  }

  final Uint8List zlibData = compressZlibDeflate(Uint8List.fromList(rawData));
  writeChunk(png, 'IDAT', zlibData);

  // IEND
  writeChunk(png, 'IEND', Uint8List(0));

  return Uint8List.fromList(png);
}

void writeChunk(List<int> png, String type, Uint8List data) {
  final int length = data.length;
  final ByteData lenBytes = ByteData(4)..setUint32(0, length, Endian.big);
  png.addAll(lenBytes.buffer.asUint8List());

  final List<int> typeBytes = type.codeUnits;
  png.addAll(typeBytes);
  png.addAll(data);

  final int crc = calculateCrc([...typeBytes, ...data]);
  final ByteData crcBytes = ByteData(4)..setUint32(0, crc, Endian.big);
  png.addAll(crcBytes.buffer.asUint8List());
}

int calculateCrc(List<int> data) {
  int crc = 0xFFFFFFFF;
  for (final b in data) {
    crc ^= b;
    for (int i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >> 1) ^ 0xEDB88320;
      } else {
        crc >>= 1;
      }
    }
  }
  return crc ^ 0xFFFFFFFF;
}

Uint8List compressZlibDeflate(Uint8List data) {
  final List<int> zlib = [];
  zlib.addAll([0x78, 0x9C]);

  int offset = 0;
  while (offset < data.length) {
    final int blockLen = math.min(65535, data.length - offset);
    final bool isLast = (offset + blockLen) >= data.length;

    zlib.add(isLast ? 0x01 : 0x00);
    zlib.add(blockLen & 0xFF);
    zlib.add((blockLen >> 8) & 0xFF);
    zlib.add((~blockLen) & 0xFF);
    zlib.add(((~blockLen) >> 8) & 0xFF);

    zlib.addAll(data.sublist(offset, offset + blockLen));
    offset += blockLen;
  }

  int s1 = 1;
  int s2 = 0;
  for (final b in data) {
    s1 = (s1 + b) % 65521;
    s2 = (s2 + s1) % 65521;
  }
  final int adler = (s2 << 16) | s1;
  final ByteData adlerBytes = ByteData(4)..setUint32(0, adler, Endian.big);
  zlib.addAll(adlerBytes.buffer.asUint8List());

  return Uint8List.fromList(zlib);
}
