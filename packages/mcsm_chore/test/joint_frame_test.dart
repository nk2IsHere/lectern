// The struct-of-arrays joint mixer (JointFrame) against the object mixer
// (mixJointParts, JointOps) it replaces in the chore engine: bit for bit.
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/src/clip/joint_frame.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

// Every NaN compares as one value. A NaN's sign differs by CPU and by the
// Dart VM's tier. `double.nan` is negative on x64 and positive on arm64.
// An optimised `math.min` or `math.max` gives the VM's positive NaN where
// the unoptimised one passes its operand on. The engine reads only NaN-ness.
final _bits = ByteData(4);
int _f32(double x) {
  if (x.isNaN) return 0x7fc00000;
  _bits.setFloat32(0, x);
  return _bits.getUint32(0);
}

int _f64(double x) {
  if (x.isNaN) return 0x7ff8000000000000;
  final b = ByteData(8)..setFloat64(0, x);
  return b.getUint64(0);
}

List<int> _jv(JointValue v) => [
  for (final x in v.rotation.storage) _f32(x),
  for (final x in v.translation.storage) _f32(x),
];

void main() {
  // Both exes' additive weights by the slerp's own formula (the engine sets
  // the flag around its evaluation) and the axis-angle form.
  for (final exact in [false, true]) {
    test('mix matches mixJointParts bit for bit (exact slerp $exact)', () {
      jointSlerpExact = exact;
      addTearDown(() => jointSlerpExact = false);
      mixRounds();
    });
  }
  otherTests();
  exactScaleTests();
}

void mixRounds() {
  final rnd = Random(1234);
  double r(double a, double b) => a + rnd.nextDouble() * (b - a);

  JointValue randomValue({bool unit = true}) {
    final q = Quaternion(r(-1, 1), r(-1, 1), r(-1, 1), r(-1, 1));
    if (unit) q.normalize();
    if (rnd.nextInt(20) == 0) q.setValues(0, 0, 0, 1);
    // Tiny rotations, where the two forms part.
    if (rnd.nextInt(10) == 0) {
      q
        ..setValues(r(-1e-4, 1e-4), r(-1e-4, 1e-4), r(-1e-4, 1e-4), 1)
        ..normalize();
    }
    return JointValue(q, Vector3(r(-2, 2), r(-2, 2), r(-2, 2)));
  }

  double weight() => switch (rnd.nextInt(12)) {
    0 => 0.0,
    1 => 1.0,
    2 => 1e-6,
    3 => r(1, 1.5),
    4 => double.nan,
    _ => r(0, 1),
  };

  {
    final f = JointFrame();
    for (var round = 0; round < 20000; round++) {
      f.reset();
      final n = 1 + rnd.nextInt(rnd.nextBool() ? 2 : 7);
      final entries = <MixEntry<JointValue>>[];
      final layer = f.layer(4);
      for (var i = 0; i < n; i++) {
        final v = randomValue();
        final w = weight();
        final mw = rnd.nextBool() ? w : weight();
        final am = rnd.nextInt(3) == 0 ? r(0, 1) : 1.0;
        final pri = rnd.nextInt(4) * 100;
        final add = rnd.nextInt(3) == 0;
        entries.add(
          MixEntry(
            v,
            priority: pri,
            weight: w,
            additiveMix: am,
            additive: add,
            maskWeight: mw,
          ),
        );
        f.addEntry(layer, 2, f.load(v), pri, w, am, add, mw);
      }
      final p = mixJointParts(entries, const JointOps());
      f.mix(layer, 2);
      expect(f.hasMain, p.hasMain, reason: 'round $round');
      expect(f.hasAdditive, p.hasAdditive, reason: 'round $round');
      expect(_f64(f.coverage), _f64(p.coverage), reason: 'round $round');
      expect(_f64(f.additiveMix), _f64(p.additiveMix), reason: 'round $round');
      if (p.hasMain) {
        expect(_jv(f.toValue(f.main)), _jv(p.main!), reason: 'round $round');
      }
      if (p.hasAdditive) {
        expect(
          _jv(f.toValue(f.additive)),
          _jv(p.additive!),
          reason: 'round $round',
        );
      }
    }
  }
}

void otherTests() {
  final rnd = Random(1234);
  double r(double a, double b) => a + rnd.nextDouble() * (b - a);

  JointValue randomValue({bool unit = true}) {
    final q = Quaternion(r(-1, 1), r(-1, 1), r(-1, 1), r(-1, 1));
    if (unit) q.normalize();
    if (rnd.nextInt(20) == 0) q.setValues(0, 0, 0, 1);
    return JointValue(q, Vector3(r(-2, 2), r(-2, 2), r(-2, 2)));
  }

  double weight() => switch (rnd.nextInt(12)) {
    0 => 0.0,
    1 => 1.0,
    2 => 1e-6,
    3 => r(1, 1.5),
    4 => double.nan,
    _ => r(0, 1),
  };

  test('lerp and applyAdditive match JointOps bit for bit', () {
    final f = JointFrame();
    for (var round = 0; round < 20000; round++) {
      f.reset();
      final a = randomValue(), b = randomValue();
      final t = rnd.nextInt(5) == 0 ? weight() : r(0, 1);
      expect(
        _jv(f.toValue(f.lerp(f.load(a), f.load(b), t))),
        _jv(const JointOps().lerp(a, b, t)),
      );
      final scale = rnd.nextBool() ? 1.0 : r(0.01, 3);
      final adjust = rnd.nextBool()
          ? null
          : (Quaternion(r(-1, 1), r(-1, 1), r(-1, 1), r(-1, 1))..normalize());
      final ops = JointOps(scale: scale, adjust: adjust);
      expect(
        _jv(f.toValue(f.applyAdditive(f.load(a), f.load(b), scale, adjust))),
        _jv(ops.applyAdditive(a, b)),
      );
    }
  });

  test('addMixed adds what addJointEntriesTo adds', () {
    final f = JointFrame();
    for (var round = 0; round < 5000; round++) {
      f.reset();
      final from = f.layer(3), to = f.layer(3);
      final ref = <MixEntry<JointValue>>[];
      final v = randomValue();
      final w = weight();
      final add = rnd.nextBool();
      f.addEntry(from, 1, f.load(v), 100, w, 1, add, w);
      final p = mixJointParts([
        MixEntry(v, priority: 100, weight: w, additive: add),
      ], const JointOps());
      final m = rnd.nextBool() ? 1.0 : r(-0.2, 1);
      final am = r(0, 1);
      final ms = rnd.nextBool() ? 1.0 : r(0, 1);
      if (m > 0) {
        addJointEntriesTo(
          p,
          ref,
          priority: 7,
          mask: m,
          additiveMix: am,
          maskScale: ms,
        );
      }
      f.addMixed(
        from,
        to,
        7,
        mask: [1, m, 1],
        outerAdditiveMix: am,
        maskScale: ms,
      );
      final got = <int>[];
      for (var e = to.has(1) ? to.head[1] : -1; e >= 0; e = f.eNext[e]) {
        got.add(e);
      }
      expect(got.length, ref.length);
      for (var i = 0; i < got.length; i++) {
        final e = got[i];
        expect(f.ePri[e], ref[i].priority);
        expect(_f64(f.eW[e]), _f64(ref[i].weight));
        expect(_f64(f.eMaskW[e]), _f64(ref[i].maskWeight));
        expect(_f64(f.eAddMix[e]), _f64(ref[i].additiveMix));
        expect(f.eAdd[e] != 0, ref[i].additive);
        expect(_jv(f.toValue(f.eSlot[e])), _jv(ref[i].value));
      }
    }
  });
}

/// The exes' slerp from the identity at a weight (both exes' engines): a
/// rotation within 1e-6 of the identity lerps, so a tiny rotation whose w
/// rounds to 1 keeps its size at weight 1 and goes at weight 0, where the
/// axis-angle form dropped it at every weight.
void exactScaleTests() {
  test('exact additive weights: the slerp formula, a lerp near identity', () {
    jointSlerpExact = true;
    addTearDown(() => jointSlerpExact = false);
    JointValue tiny() =>
        JointValue(Quaternion(-0.0002336, 0, 0, 1), Vector3.zero());
    final ops = const JointOps();
    final one = ops.scaleAdditive(tiny(), 1).rotation;
    expect([one.x, one.w], [_r32(-0.0002336), 1.0]);
    final none = ops.scaleAdditive(tiny(), 0).rotation;
    expect([none.x, none.y, none.z, none.w], [0.0, 0.0, 0.0, 1.0]);
    final half = ops.scaleAdditive(tiny(), 0.5).rotation;
    expect(half.x, _r32(_r32(-0.0002336) * 0.5));
    // A large rotation: sin(wθ)/sin θ of a 90° turn at a third.
    final q = Quaternion(0, sqrt1_2, 0, sqrt1_2);
    final third = ops.scaleAdditive(JointValue(q, Vector3.zero()), 1 / 3);
    expect(third.rotation.y, closeTo(sin(pi / 12), 1e-7));
    expect(third.rotation.w, closeTo(cos(pi / 12), 1e-7));
  });
}

double _r32(double x) => (Float32List(1)..[0] = x)[0];
