// Half floats from and to doubles, for frames whose values go beyond white.
import 'dart:typed_data';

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
