// An OpenEXR writer for frames whose values go beyond white. It writes one part
// of scan lines without compression and the channels R, G, B and A in half
// floats (openexr.com "OpenEXR File Layout").
import 'dart:convert';
import 'dart:typed_data';

import 'half_floats.dart';

/// Returns the OpenEXR file of the [width] x [height] frame [rgba], four
/// floats a pixel with the top row first, in half floats.
Uint8List halfExr(Float32List rgba, int width, int height) {
  final head = BytesBuilder();
  void bytes(List<int> b) => head.add(b);
  void int32(int v) =>
      bytes((ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List());
  void float32(double v) => bytes(
    (ByteData(4)..setFloat32(0, v, Endian.little)).buffer.asUint8List(),
  );
  void text(String s) => bytes([...ascii.encode(s), 0]);
  void attribute(String name, String type, int size) {
    text(name);
    text(type);
    int32(size);
  }

  bytes(const [0x76, 0x2f, 0x31, 0x01, 2, 0, 0, 0]);
  // The channels in the file's alphabetical order.
  const channels = ['A', 'B', 'G', 'R'];
  attribute('channels', 'chlist', channels.length * 18 + 1);
  for (final c in channels) {
    text(c);
    int32(1);
    bytes(const [0, 0, 0, 0]);
    int32(1);
    int32(1);
  }
  bytes(const [0]);
  attribute('compression', 'compression', 1);
  bytes(const [0]);
  for (final window in ['dataWindow', 'displayWindow']) {
    attribute(window, 'box2i', 16);
    int32(0);
    int32(0);
    int32(width - 1);
    int32(height - 1);
  }
  attribute('lineOrder', 'lineOrder', 1);
  bytes(const [0]);
  attribute('pixelAspectRatio', 'float', 4);
  float32(1);
  attribute('screenWindowCenter', 'v2f', 8);
  float32(0);
  float32(0);
  attribute('screenWindowWidth', 'float', 4);
  float32(1);
  bytes(const [0]);
  final header = head.takeBytes();
  final line = width * channels.length * 2;
  final block = 8 + line;
  final out = ByteData(header.length + height * 8 + height * block);
  out.buffer.asUint8List().setAll(0, header);
  final first = header.length + height * 8;
  for (var y = 0; y < height; y++) {
    out.setUint64(header.length + y * 8, first + y * block, Endian.little);
    var at = first + y * block;
    out
      ..setInt32(at, y, Endian.little)
      ..setInt32(at + 4, line, Endian.little);
    at += 8;
    // The source channel of each file channel A, B, G, R.
    for (final k in const [3, 2, 1, 0]) {
      for (var x = 0; x < width; x++) {
        out.setUint16(
          at,
          halfBits(rgba[(y * width + x) * 4 + k]),
          Endian.little,
        );
        at += 2;
      }
    }
  }
  return out.buffer.asUint8List();
}
