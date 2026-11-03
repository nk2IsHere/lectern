// Float32 rounding and the bit views the CRT functions work on.
part of '../../ucrt.dart';

final _u32f = Float32List(1);
final _u32 = Uint32List.view(_u32f.buffer);
final _u64f = Float64List(1);
final _u64 = Uint64List.view(_u64f.buffer);

/// [x] rounded to float32, as storing a C `float` (NaN keeps its sign).
@pragma('vm:prefer-inline')
double r32(double x) {
  _u32f[0] = x;
  return _u32f[0];
}

/// The float32 bits of [x] (a float32 value).
@pragma('vm:prefer-inline')
int f32Bits(double x) {
  _u32f[0] = x;
  return _u32[0];
}

/// The float32 with bits [b].
@pragma('vm:prefer-inline')
double f32FromBits(int b) {
  _u32[0] = b & 0xFFFFFFFF;
  return _u32f[0];
}

/// The float64 bits of [x].
@pragma('vm:prefer-inline')
int f64Bits(double x) {
  _u64f[0] = x;
  return _u64[0];
}

/// The float64 with bits [b].
@pragma('vm:prefer-inline')
double f64FromBits(int b) {
  _u64[0] = b;
  return _u64f[0];
}

/// The CRT's NaN for a domain error: sign set, quiet bit only.
final double crtNaN = f32FromBits(0xFFC00000);

/// A NaN argument as the CRT hands it back: the float's quiet bit set
/// (`bts ecx, 22`), sign and payload kept.
double _quiet(double x) => f32FromBits(f32Bits(x) | 0x400000);

/// `-x` as `xorps` with the sign mask (exact for every value, NaN too).
@pragma('vm:prefer-inline')
double _neg(double x) => f64FromBits(f64Bits(x) ^ 0x8000000000000000);
