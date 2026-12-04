import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

part 'values_function.dart';

/// One pre-shader of a material's compiled data (T3MaterialPreShader): the
/// value type of its result, its flags (bit 1 picks the parameter buffer),
/// where its byte code starts and the scalar its result is written to.
class PreShader {
  const PreShader(this.valueType, this.flags, this.offset, this.scalarOffset);
  final int valueType, flags, offset, scalarOffset;

  /// The parameter buffer it writes: 0 when flag bit 1 is set, else 1.
  int get buffer => (flags >> 1) & 1 == 1 ? 0 : 1;

  /// How many scalars it writes: 1–4 for value types 0–3, 4 above.
  int get width => valueType < 4 ? valueType + 1 : 4;
}

/// The float functions the byte code calls, the exe's UCRT ones by default
/// (packages/mcsm_math ucrt.dart); a check can stand others in.
class PreShaderMath {
  const PreShaderMath();
  double sin(double x) => ucrt.sinf(x);
  double cos(double x) => ucrt.cosf(x);
  double tan(double x) => ucrt.tanf(x);
  double asin(double x) => ucrt.asinf(x);
  double acos(double x) => ucrt.acosf(x);
  double atan(double x) => ucrt.atanf(x);
  double atan2(double y, double x) => ucrt.atan2f(y, x);
  double pow(double x, double y) => ucrt.powf(x, y);

  /// `modff`'s fraction.
  double fraction(double x) => ucrt.modff(x).$2;
}

/// Runs a material's pre-shaders in order, as the exe does when the
/// material's inputs change (formats/s2/materials.md "Pre-shaders"): each
/// program is a byte code over a stack of four-float values that shares one
/// stack with the programs before it; at its end the top value is taken and
/// its first [PreShader.width] scalars go to [buffers] at the program's
/// scalar offset (none when that offset is negative).
///
/// [inputs] are the pre-shader parameter scalars (mPreShaderScalarOffset),
/// [time] the value the time opcode pushes. Every step is the exe's SSE
/// instruction in its operand order, NaNs included, so results are its bits
/// on any host.
void runPreShaders(
  Uint8List code,
  List<PreShader> shaders,
  Float32List inputs,
  double time,
  List<Float32List> buffers, {
  PreShaderMath math = const PreShaderMath(),
}) {
  final vm = _PreShaderVm(code, inputs, time, math);
  for (final s in shaders) {
    final out = vm.run(s.offset);
    if (s.scalarOffset < 0) continue;
    final b = buffers[s.buffer];
    final bits = b.buffer.asUint32List(b.offsetInBytes, b.length);
    for (var k = 0; k < s.width; k++) {
      final i = s.scalarOffset + k;
      if (i < b.length) bits[i] = out[k];
    }
  }
}

double _r(double x) => ucrt.r32(x);

/// An SSE result: a NaN comes from the destination operand [a] if it is
/// one, else from the source [b], else it is the default NaN (sign set).
/// Operands read from float32 storage arrive already quieted, as SSE
/// quiets them.
double _nan(double r, double a, double b) =>
    !r.isNaN ? r : (a.isNaN ? a : (b.isNaN ? b : ucrt.crtNaN));

double _add(double a, double b) => _nan(_r(a + b), a, b);
double _sub(double a, double b) => _nan(_r(a - b), a, b);
double _mul(double a, double b) => _nan(_r(a * b), a, b);
double _div(double a, double b) => _nan(_r(a / b), a, b);
double _sqrt(double x) => ucrt.sqrtf(x);

final _c059 = ucrt.f32FromBits(0x3f170a3d);
final _c030 = ucrt.f32FromBits(0x3e99999a);
final _c011 = ucrt.f32FromBits(0x3de147ae);
final _eps = ucrt.f32FromBits(0x358637bd);
const _one = 0x3f800000;

/// The interpreter's state: the stack (64 values of four floats, kept as
/// bits so moves carry any NaN unchanged) and its count, kept across a
/// material's programs.
class _PreShaderVm {
  _PreShaderVm(this.code, Float32List inputs, double time, this.math)
    : inputs = inputs.buffer.asUint32List(inputs.offsetInBytes, inputs.length),
      time = ucrt.f32Bits(time);
  final Uint8List code;
  final Uint32List inputs;
  final int time;
  final PreShaderMath math;
  final w = Uint32List(64 * 4);
  late final s = w.buffer.asFloat32List();
  int n = 0;
  late final _bd = ByteData.sublistView(code);

  int _in(int i) => i < inputs.length ? inputs[i] : 0;
  double _inF(int i) => ucrt.f32FromBits(_in(i));
  int _c(int at) => _bd.getUint32(at, Endian.little);

  void _set(int o, int x, int y, int z, int w_) {
    w[o] = x;
    w[o + 1] = y;
    w[o + 2] = z;
    w[o + 3] = w_;
  }

  void _push(int x, int y, int z, int w_) => _set(4 * n++, x, y, z, w_);

  /// The top's slot after popping it.
  int _pop() => 4 * --n;
  int get _top => 4 * (n - 1);

  void _unary(double Function(double) f) {
    final o = _top;
    for (var k = 0; k < 4; k++) {
      s[o + k] = f(s[o + k]);
    }
  }

  void _unaryBits(int Function(int) f) {
    final o = _top;
    for (var k = 0; k < 4; k++) {
      w[o + k] = f(w[o + k]);
    }
  }

  /// Pops the top `t` and writes `f(t, u)` per component over the second
  /// `u`.
  void _binary(double Function(double t, double u) f) {
    final t = _pop(), u = _top;
    for (var k = 0; k < 4; k++) {
      s[u + k] = f(s[t + k], s[u + k]);
    }
  }

  /// As [_binary], keeping the bits of the second where [takeU] holds and
  /// of the top elsewhere.
  void _choose(bool Function(double t, double u) takeU) {
    final t = _pop(), u = _top;
    for (var k = 0; k < 4; k++) {
      if (!takeU(s[t + k], s[u + k])) w[u + k] = w[t + k];
    }
  }

  void _splat(int o, int bits) => _set(o, bits, bits, bits, bits);

  /// Pops four values, top `t`, second `u`, third `a`, fourth `b`, and
  /// leaves [takeB] ? b : a in the fourth's slot (comparing x only).
  void _select(bool Function(double t, double u) takeB) {
    final t = _pop(), u = _pop(), a = _pop(), b = _top;
    if (!takeB(s[t], s[u])) w.setRange(b, b + 4, w, a);
  }

  Uint32List run(int pc) {
    while (pc < code.length) {
      final op = code[pc++];
      switch (op) {
        case 0x00:
          break;
        case 0x02:
          final v = _c(pc);
          pc += 4;
          _push(v, v, v, v);
        case 0x03:
          _push(_c(pc), _c(pc + 4), 0, 0);
          pc += 8;
        case 0x04:
          _push(_c(pc), _c(pc + 4), _c(pc + 8), 0);
          pc += 12;
        case 0x05:
          _push(_c(pc), _c(pc + 4), _c(pc + 8), _c(pc + 12));
          pc += 16;
        case 0x06:
          final v = _in(code[pc++]);
          _push(v, v, v, v);
        case 0x07:
          final i = code[pc++];
          _push(_in(i), _in(i + 1), 0, 0);
        case 0x08:
          final i = code[pc++];
          _push(_in(i), _in(i + 1), _in(i + 2), 0);
        case 0x09:
          final i = code[pc++];
          _push(_in(i), _in(i + 1), _in(i + 2), _in(i + 3));
        case 0x0a:
          _unaryBits((x) => x ^ 0x80000000);
        case 0x0b:
          _unary((x) => _sub(1, x));
        case 0x0c:
          _unary((x) => _mul(x, 2));
        case 0x0d:
          _unaryBits(
            (x) => ucrt.f32Bits(_sqrt(ucrt.f32FromBits(x & 0x7fffffff))),
          );
        case 0x0e:
          // Saturate as two compares: a NaN fails the first and becomes 0.
          _unaryBits((x) {
            final v = ucrt.f32FromBits(x) >= 0 ? x : 0;
            return _r(ucrt.f32FromBits(v) - 1) >= 0 ? _one : v;
          });
        case 0x0f:
          final o = _top;
          final y = _mul(s[o + 1], _c059), x = _mul(s[o], _c030);
          s[o] = _add(_add(y, x), _mul(s[o + 2], _c011));
          _splat(o, w[o]);
        case 0x10:
          final o = _top;
          var d = _add(_mul(s[o], s[o]), _mul(s[o + 1], s[o + 1]));
          d = _add(d, _mul(s[o + 2], s[o + 2]));
          s[o] = _sqrt(_add(d, _mul(s[o + 3], s[o + 3])));
          _splat(o, w[o]);
        case 0x11:
          _unary(math.sin);
        case 0x12:
          _unary(math.cos);
        case 0x13:
          _unary(math.tan);
        case 0x14:
          // The x sum takes the top as destination, the others the second.
          final t = _pop(), u = _top;
          s[u] = _add(s[t], s[u]);
          for (var k = 1; k < 4; k++) {
            s[u + k] = _add(s[u + k], s[t + k]);
          }
        case 0x15:
          _binary(_sub);
        case 0x16:
          final t = _pop(), u = _top;
          s[u] = _mul(s[t], s[u]);
          for (var k = 1; k < 4; k++) {
            s[u + k] = _mul(s[u + k], s[t + k]);
          }
        case 0x17:
          _binary(_div);
        case 0x18:
          // A power of a positive base only; NaN or ≤ 0 gives +0.
          _binary((t, u) => t > 0 ? math.pow(t, u) : 0.0);
        case 0x19:
          final t = _pop(), u = _top;
          var d = _add(_mul(s[t + 1], s[u + 1]), _mul(s[t], s[u]));
          d = _add(d, _mul(s[t + 2], s[u + 2]));
          s[u] = _add(d, _mul(s[t + 3], s[u + 3]));
          _splat(u, w[u]);
        case 0x1a:
          _cross();
        case 0x1b:
          // Lerp: (second − top)·third + top, over the third.
          final c = _pop(), b = _pop(), a = _top;
          for (var k = 0; k < 4; k++) {
            s[a + k] = _add(_mul(_sub(s[b + k], s[c + k]), s[a + k]), s[c + k]);
          }
        case 0x1c:
          // x and y scaled by the second's x, z kept, w cleared.
          final t = _pop(), u = _top;
          final ux = s[u];
          s[u] = _mul(s[t], ux);
          s[u + 1] = _mul(ux, s[t + 1]);
          w[u + 2] = w[t + 2];
          w[u + 3] = 0;
        case 0x1d:
          _swizzle(pc);
          pc += 4;
        case 0x1e || 0x1f || 0x20 || 0x21:
          final o = _top;
          _splat(o, w[o + op - 0x1e]);
        case 0x22:
          _transform2d(code[pc], code[pc + 1]);
          pc += 2;
        case 0x23:
          _push(time, time, time, time);
        case 0x24:
          _unary(math.asin);
        case 0x25:
          _unary(math.acos);
        case 0x26:
          _unary(math.atan);
        case 0x27:
          _unaryBits((x) => x & 0x7fffffff);
        case 0x28:
          _unaryBits((x) => _round(x, up: false));
        case 0x29:
          _unaryBits((x) => _round(x, up: true));
        case 0x2a:
          _unary(math.fraction);
        case 0x2b:
          _normalize();
        case 0x2c:
          _unary((x) => _div(1, x));
        case 0x2d:
          // 1/√x with x held at 1e-6 from below (NaN too).
          _unary((x) => _div(1, _sqrt(_sub(x, _eps) >= 0 ? x : _eps)));
        case 0x2e:
          _reflect();
        case 0x2f:
          _choose((t, u) => _sub(t, u) >= 0);
        case 0x30:
          _choose((t, u) => !(_sub(t, u) >= 0));
        case 0x31:
          _binary(math.atan2);
        case 0x32:
          final t = _pop(), u = _top;
          _set(u, w[u], w[t], 0, 0);
        case 0x33:
          final t = _pop(), u = _pop(), v = _top;
          _set(v, w[v], w[u], w[t], 0);
        case 0x34:
          final t = _pop(), u = _pop(), v = _pop(), x = _top;
          _set(x, w[x], w[v], w[u], w[t]);
        case 0x36:
          // Unordered compares as equal (the flags ucomiss leaves).
          _select((t, u) => !(t == u || t.isNaN || u.isNaN));
        case 0x37:
          _select((t, u) => t == u || t.isNaN || u.isNaN);
        case 0x38:
          _select((t, u) => t >= u);
        case 0x39:
          _select((t, u) => t > u);
        case 0x3a:
          _select((t, u) => u >= t);
        case 0x3b:
          _select((t, u) => u > t);
        default:
          // 0x01, 0x35 and anything above 0x3b end the program.
          return _end();
      }
    }
    return _end();
  }

  /// The popped top, or zeros when the stack is empty (the caller's
  /// cleared result).
  Uint32List _end() {
    final out = Uint32List(4);
    if (n > 0) out.setRange(0, 4, w, _pop());
    return out;
  }

  void _cross() {
    final t = _pop(), u = _top;
    final tx = s[t], ty = s[t + 1], tz = s[t + 2];
    final ux = s[u], uy = s[u + 1], uz = s[u + 2];
    s[u] = _sub(_mul(uz, ty), _mul(tz, uy));
    s[u + 1] = _sub(_mul(ux, tz), _mul(tx, uz));
    s[u + 2] = _sub(_mul(tx, uy), _mul(ux, ty));
    w[u + 3] = 0;
  }

  /// The top's components rearranged: per destination a selector byte,
  /// 1–4 a source component, 5 zero, 6 one, 0 ends the rearrangement
  /// (later components kept), others keep that component.
  void _swizzle(int at) {
    final o = _top;
    final src = Uint32List.fromList(w.sublist(o, o + 4));
    for (var k = 0; k < 4; k++) {
      final sel = code[at + k];
      if (sel == 0) break;
      if (sel <= 4) {
        w[o + k] = src[sel - 1];
      } else if (sel == 5) {
        w[o + k] = 0;
      } else if (sel == 6) {
        w[o + k] = _one;
      }
    }
  }

  /// The top's x, y through a 2×2 matrix and offset from the inputs:
  /// x' = (y·m2 + x·m0) + o0, y' = (y·m3 + x·m1) + o1, z and w cleared.
  void _transform2d(int m, int off) {
    final o = _top;
    final x = s[o], y = s[o + 1];
    s[o] = _add(_add(_mul(y, _inF(m + 2)), _mul(x, _inF(m))), _inF(off));
    s[o + 1] = _add(
      _add(_mul(y, _inF(m + 3)), _mul(x, _inF(m + 1))),
      _inF(off + 1),
    );
    w[o + 2] = 0;
    w[o + 3] = 0;
  }

  /// The top over its length; x and z take the reciprocal as destination,
  /// y and w themselves.
  void _normalize() {
    final o = _top;
    final x = s[o], y = s[o + 1], z = s[o + 2], ww = s[o + 3];
    var d = _add(_mul(y, y), _mul(x, x));
    d = _add(_add(d, _mul(z, z)), _mul(ww, ww));
    final inv = _div(1, _sqrt(d));
    s[o] = _mul(inv, x);
    s[o + 1] = _mul(y, inv);
    s[o + 2] = _mul(inv, z);
    s[o + 3] = _mul(ww, inv);
  }

  /// The top `i` reflected about the second `nn`: i − (nn·2)·dot(i, nn).
  void _reflect() {
    final t = _pop(), u = _top;
    var d = _add(_mul(s[t], s[u]), _mul(s[t + 1], s[u + 1]));
    d = _add(d, _mul(s[t + 2], s[u + 2]));
    d = _add(d, _mul(s[t + 3], s[u + 3]));
    for (var k = 0; k < 4; k++) {
      s[u + k] = _sub(s[t + k], _mul(_mul(s[u + k], 2), d));
    }
  }
}

/// Floor ([up] false) or ceiling through a truncating conversion: a value
/// the conversion cannot hold (its 0x80000000 answer, NaNs included) or
/// one already integral (signed zeros too) is kept as it is.
int _round(int bits, {required bool up}) {
  final x = ucrt.f32FromBits(bits);
  if (x.isNaN || x >= 2147483648.0 || x <= -2147483648.0) return bits;
  final i = x.truncate();
  if (i.toDouble() == x) return bits;
  final neg = bits >> 31 == 1;
  return ucrt.f32Bits((up ? (neg ? i : i + 1) : (neg ? i - 1 : i)).toDouble());
}
