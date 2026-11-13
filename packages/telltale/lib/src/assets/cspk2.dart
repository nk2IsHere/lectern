import 'dart:math';
import 'dart:typed_data';

import '../errors.dart';

/// One channel's keys: times in seconds and 3 (translation) or 4 (x, y, z, w
/// rotation) floats per key, in stream order.
class ChannelKeys {
  ChannelKeys(this.times, this.values);
  final Float32List times;
  final Float32List values;
  int get length => times.length;
}

/// Per-bone translation and rotation keys of a `CompressedSkeletonPoseKeys2`
/// value, stored (not yet bone-adjusted) local transforms, each channel keyed
/// at its own times.
class SkeletalTracks {
  SkeletalTracks(
    this.bones,
    this.flags,
    this.translations,
    this.rotations, {
    this.streamOrdered = true,
  });

  /// Bone symbols (CRC-64 of the name).
  final List<int> bones;

  /// The value's flags (they apply to every bone, as for S1's keys).
  final int flags;

  /// Per bone; null when the stream has no key for that channel.
  final List<ChannelKeys?> translations, rotations;

  /// Whether each key header comes no earlier in the stream than the key it
  /// replaces is passed: the exe reads headers in stream order only while
  /// their channel's current key is due, so per-channel evaluation equals
  /// the exe's only then.
  final bool streamOrdered;
}

// The exe's constants, as float32 values (formats/telltale/visual/
// animation.md "CompressedSkeletonPoseKeys2 (S2)").
const _inv65535 = 1.5259021893143654e-05;
const _inv20 = 9.536752259009518e-07;
const _inv22 = 2.3841863594498136e-07;
const _inv10 = 0.0009775171056389809;
const _inv11 = 0.0004885197849944234;
const _rotA = 1.3487003798218211e-06;
const _rotBC = 3.3717486758177984e-07;
const _halfSqrt2 = -0.7071067690849304;

final _f32 = Float32List(1);

/// [x] rounded to float32: every step below is one SSE operation, and an
/// IEEE double result rounded once to float32 equals the float32 result for
/// +, −, ×, ÷ and √.
double _f(double x) {
  _f32[0] = x;
  return _f32[0];
}

/// S2 `CompressedSkeletonPoseKeys2` (see formats/telltale/visual/
/// animation.md "CompressedSkeletonPoseKeys2 (S2)"): every key decoded in
/// float32 in the exe's operation order, so the keys equal the exe's bit for
/// bit. Throws unless the key headers consume the value stream exactly.
SkeletalTracks decodeCspk2(Uint8List blob, {int flags = 0}) {
  Never bad(String m) =>
      throw TelltaleFormatError('CompressedSkeletonPoseKeys2: $m');
  if (blob.length < 0x60) bad('${blob.length} bytes, header needs 96');
  final d = ByteData.sublistView(blob);
  double fl(int o) => d.getFloat32(o, Endian.little);
  List<double> vec(int o) => [fl(o), fl(o + 4), fl(o + 8)];
  final minDV = vec(0x00), minDQ = vec(0x18), minV = vec(0x30);
  // Ranges are scaled by 1/(2^bits − 1) once, before any key.
  List<double> scaled(int o, double cx, double cyz) => [
    _f(fl(o) * cx),
    _f(fl(o + 4) * cyz),
    _f(fl(o + 8) * cyz),
  ];
  final rngDV = scaled(0x0c, _inv10, _inv11);
  final rngDQ = scaled(0x24, _inv10, _inv11);
  final rngV = scaled(0x3c, _inv20, _inv22);
  final timeScale = fl(0x48);
  final nb = d.getUint16(0x4c, Endian.little);
  final sds = d.getUint32(0x50, Endian.little);
  final bones0 = 0x60 + sds, keys0 = bones0 + 8 * nb;
  if (keys0 > blob.length || (blob.length - keys0) % 4 != 0) {
    bad('bones end at $keys0, blob is ${blob.length}');
  }
  final bones = [
    for (var i = 0; i < nb; i++) d.getUint64(bones0 + 8 * i, Endian.little),
  ];

  var vs = 0x60;
  // Four queues of packs of 4: absolute T, delta T, absolute R, delta R.
  final queues = List.generate(4, (_) => <List<double>>[]);
  final taken = List.filled(4, 4);
  List<double> field3(int a, int b, int c, List<double> rng, List<double> mn) =>
      [
        _f(_f(a * rng[0]) + mn[0]),
        _f(_f(b * rng[1]) + mn[1]),
        _f(_f(c * rng[2]) + mn[2]),
      ];
  double wOf(double x, double y, double z) {
    final t = _f(_f(_f(1 - _f(x * x)) - _f(y * y)) - _f(z * z));
    return _f(sqrt(max(0.0, t)));
  }

  void load(int q) {
    final delta = q == 1 || q == 3;
    final size = delta ? 16 : 32;
    if (vs + size > 0x60 + sds) bad('value stream overrun at key pack');
    final pack = <List<double>>[];
    for (var lane = 0; lane < 4; lane++) {
      final lo = d.getUint32(vs + 4 * lane, Endian.little);
      if (delta) {
        final v = field3(
          lo & 0x3ff,
          lo >> 10 & 0x7ff,
          lo >> 21 & 0x7ff,
          q == 1 ? rngDV : rngDQ,
          q == 1 ? minDV : minDQ,
        );
        pack.add(q == 1 ? v : [...v, wOf(v[0], v[1], v[2])]);
        continue;
      }
      final hi = d.getUint32(vs + 16 + 4 * lane, Endian.little);
      final a = (lo & 0x3ff) | (hi & 0x3ff) << 10;
      final b = (lo >> 10 & 0x7ff) | (hi >> 10 & 0x7ff) << 11;
      final c = (lo >> 21 & 0x7ff) | (hi >> 21 & 0x7ff) << 11;
      if (q == 0) {
        pack.add(field3(a, b, c, rngV, minV));
      } else {
        final x = _f(_f(a * _rotA) + _halfSqrt2);
        final y = _f(_f(b * _rotBC) + _halfSqrt2);
        final z = _f(_f(c * _rotBC) + _halfSqrt2);
        pack.add([x, y, z, wOf(x, y, z)]);
      }
    }
    vs += size;
    queues[q]
      ..clear()
      ..addAll(pack);
    taken[q] = 0;
  }

  List<double> take(int q) {
    if (taken[q] == 4) load(q);
    return queues[q][taken[q]++];
  }

  final tTimes = List.generate(nb, (_) => <double>[]);
  final rTimes = List.generate(nb, (_) => <double>[]);
  final tVals = List.generate(nb, (_) => <double>[]);
  final rVals = List.generate(nb, (_) => <double>[]);
  // The channel state before its first key: T = 0, Q = identity.
  final curT = List.generate(nb, (_) => [0.0, 0.0, 0.0]);
  final curQ = List.generate(nb, (_) => [0.0, 0.0, 0.0, 1.0]);
  var ordered = true, replaced = 0.0;
  for (var o = keys0; o < blob.length; o += 4) {
    final w = d.getUint32(o, Endian.little);
    final bone = w >> 16 & 0xfff;
    if (bone >= nb) bad('key for bone $bone of $nb');
    final time = _f(_f((w & 0xffff) * _inv65535) * timeScale);
    final delta = w & 0x80000000 != 0;
    final rot = w & 0x40000000 != 0;
    final chTimes = rot ? rTimes[bone] : tTimes[bone];
    // A first key replaces the reset key (time −1), due from time 0 on,
    // since playback times are never negative.
    final due = chTimes.isEmpty ? 0.0 : chTimes.last;
    if (due < replaced) ordered = false;
    replaced = due;
    if (rot) {
      if (delta) {
        final dq = take(3), p = curQ[bone];
        final px = p[0], py = p[1], pz = p[2], pw = p[3];
        final dx = dq[0], dy = dq[1], dz = dq[2], dw = dq[3];
        // Q = prev ⊗ delta, each sum in the exe's order.
        curQ[bone] = [
          _f(_f(_f(_f(pw * dx) + _f(px * dw)) + _f(py * dz)) - _f(pz * dy)),
          _f(_f(_f(_f(py * dw) + _f(pw * dy)) + _f(pz * dx)) - _f(px * dz)),
          _f(_f(_f(_f(pz * dw) + _f(pw * dz)) + _f(px * dy)) - _f(py * dx)),
          _f(_f(_f(_f(pw * dw) - _f(px * dx)) - _f(py * dy)) - _f(pz * dz)),
        ];
      } else {
        final arr = take(2), sel = w >> 28 & 3;
        curQ[bone] = [arr[sel], arr[sel ^ 1], arr[sel ^ 2], arr[sel ^ 3]];
      }
      rTimes[bone].add(time);
      rVals[bone].addAll(curQ[bone]);
    } else {
      if (delta) {
        final dv = take(1), p = curT[bone];
        curT[bone] = [_f(p[0] + dv[0]), _f(p[1] + dv[1]), _f(p[2] + dv[2])];
      } else {
        curT[bone] = take(0);
      }
      tTimes[bone].add(time);
      tVals[bone].addAll(curT[bone]);
    }
  }
  if (vs != 0x60 + sds) bad('keys use ${vs - 0x60} of $sds value bytes');
  ChannelKeys? keys(List<double> t, List<double> v) => t.isEmpty
      ? null
      : ChannelKeys(Float32List.fromList(t), Float32List.fromList(v));
  return SkeletalTracks(
    bones,
    flags,
    [for (var b = 0; b < nb; b++) keys(tTimes[b], tVals[b])],
    [for (var b = 0; b < nb; b++) keys(rTimes[b], rVals[b])],
    streamOrdered: ordered,
  );
}

/// The keys around [t] as the exe's evaluator holds them: before the first
/// key it holds that key's value (time −1), past the last it keeps the last
/// two, so the fraction may exceed 1.
(double, int, double, int) _around(ChannelKeys c, double t) {
  final n = c.length;
  if (t < c.times[0] || n == 1) return (-1.0, 0, c.times[0], 0);
  var k = 1;
  while (k < n - 1 && c.times[k] <= t) {
    k++;
  }
  return (c.times[k - 1], k - 1, c.times[k], k);
}

/// A translation channel at [t], the exe's way: `p + f·(n − p)` with
/// `f = (t − tp) · (1 / (tn − tp))`, never clamped, in float32
/// (formats/telltale/visual/animation.md "CompressedSkeletonPoseKeys2
/// (S2)", playback).
List<double> evalCspk2Translation(ChannelKeys c, double t) {
  final (tp, p, tn, n) = _around(c, t);
  final f = _f(_f(t - tp) * _f(1 / _f(tn - tp)));
  return [
    for (var j = 0; j < 3; j++)
      _f(
        c.values[p * 3 + j] +
            _f(f * _f(c.values[n * 3 + j] - c.values[p * 3 + j])),
      ),
  ];
}

/// A rotation channel at [t], the exe's way: a hemisphere-corrected nlerp
/// with the same unclamped fraction, normalised by `1 / √|q|²`, in float32.
List<double> evalCspk2Rotation(ChannelKeys c, double t) {
  final (tp, p, tn, n) = _around(c, t);
  final f = _f(_f(t - tp) * _f(1 / _f(tn - tp)));
  final omf = _f(1 - f);
  double a(int j) => c.values[p * 4 + j];
  double b(int j) => c.values[n * 4 + j];
  final dot = _f(
    _f(_f(_f(b(0) * a(0)) + _f(b(1) * a(1))) + _f(b(2) * a(2))) +
        _f(b(3) * a(3)),
  );
  final sf = _f((dot >= 0 ? 1.0 : -1.0) * f);
  final q = [for (var j = 0; j < 4; j++) _f(_f(a(j) * omf) + _f(sf * b(j)))];
  final len2 = _f(
    _f(_f(_f(q[0] * q[0]) + _f(q[1] * q[1])) + _f(q[2] * q[2])) +
        _f(q[3] * q[3]),
  );
  final inv = _f(1 / _f(sqrt(len2)));
  return [for (final x in q) _f(x * inv)];
}
