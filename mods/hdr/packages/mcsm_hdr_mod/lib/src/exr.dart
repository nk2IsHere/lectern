// An OpenEXR writer for the captures of the HDR output: one part of scan
// lines without compression, the channels R, G, B and A in half floats
// (openexr.com "OpenEXR File Layout").
import 'dart:convert';
import 'dart:typed_data';

/// Returns the OpenEXR file of the [width] x [height] picture [rgba], four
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

final _bits = ByteData(4);

/// Returns the bits of [v] as a half float, rounded to the nearest even.
/// Values past the half's range become infinity.
int halfBits(double v) {
  _bits.setFloat32(0, v);
  final f = _bits.getUint32(0);
  final sign = (f >> 16) & 0x8000;
  final exp = (f >> 23) & 0xff;
  var mant = f & 0x7fffff;
  if (exp == 0xff) return sign | 0x7c00 | (mant != 0 ? 0x200 : 0);
  final e = exp - 127 + 15;
  if (e >= 0x1f) return sign | 0x7c00;
  if (e <= 0) {
    if (e < -10) return sign;
    mant |= 0x800000;
    final shift = 14 - e;
    var h = mant >> shift;
    final rest = mant & ((1 << shift) - 1), half = 1 << (shift - 1);
    if (rest > half || (rest == half && (h & 1) == 1)) h++;
    return sign | h;
  }
  var h = (e << 10) | (mant >> 13);
  final rest = mant & 0x1fff;
  if (rest > 0x1000 || (rest == 0x1000 && (h & 1) == 1)) h++;
  return sign | h;
}

/// Returns the RGBA floats of [pixels] pixels of [data], the bytes of
/// `ImageByteFormat.rawUnmodified` of an image of half floats, 8 bytes a
/// pixel, or of floats, 16 bytes a pixel.
Float32List readExtended(ByteData data, int pixels) {
  if (data.lengthInBytes >= pixels * 16) {
    return Float32List.sublistView(data, 0, pixels * 16);
  }
  final out = Float32List(pixels * 4);
  for (var i = 0; i < out.length; i++) {
    out[i] = halfValue(data.getUint16(i * 2, Endian.host));
  }
  return out;
}

/// Returns the value of the half float bits [h].
double halfValue(int h) {
  final sign = (h & 0x8000) != 0 ? -1.0 : 1.0;
  final exp = (h >> 10) & 0x1f;
  final mant = h & 0x3ff;
  if (exp == 0) return sign * mant / 1024 / 16384;
  if (exp == 0x1f) return mant == 0 ? sign * double.infinity : double.nan;
  return sign * (1 + mant / 1024) * _pow2(exp - 15);
}

double _pow2(int e) {
  var v = 1.0;
  for (var i = 0; i < e.abs(); i++) {
    v *= 2;
  }
  return e < 0 ? 1 / v : v;
}
