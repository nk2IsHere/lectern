import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  group('the math module', () {
    test('SetEuler is qY ⊗ qZ ⊗ qX and GetEuler inverts it', () {
      final x = 10 * math.pi / 180,
          y = 20 * math.pi / 180,
          z = 30 * math.pi / 180;
      final q = Quat.fromEuler(x, y, z);
      Quat axis(double ax, double ay, double az, double a) => Quat(
        ax * math.sin(a / 2),
        ay * math.sin(a / 2),
        az * math.sin(a / 2),
        math.cos(a / 2),
      );
      final ref = axis(0, 1, 0, y) * axis(0, 0, 1, z) * axis(1, 0, 0, x);
      for (final (a, b) in [
        (q.x, ref.x),
        (q.y, ref.y),
        (q.z, ref.z),
        (q.w, ref.w),
      ]) {
        expect(a, closeTo(b, 1e-6));
      }
      final (ex, ey, ez) = q.toEuler();
      expect(
        [ex, ey, ez],
        [closeTo(x, 1e-5), closeTo(y, 1e-5), closeTo(z, 1e-5)],
      );
    });

    test('GetEuler gives +π/2 attitude at both poles (an exe quirk)', () {
      final north = Quat.fromEuler(0, 0, math.pi / 2);
      final south = Quat.fromEuler(0, 0, -math.pi / 2);
      expect(north.toEuler().$3, closeTo(math.pi / 2, 1e-6));
      expect(south.toEuler().$3, closeTo(math.pi / 2, 1e-6));
    });

    test('rotate turns +Z by a heading of 90° to +X', () {
      final q = Quat.fromEuler(0, math.pi / 2, 0);
      final v = q.rotate(const Vec(0, 0, 1));
      expect(
        [v.x, v.y, v.z],
        [closeTo(1, 1e-6), closeTo(0, 1e-6), closeTo(0, 1e-6)],
      );
    });

    test(
      'the eps rule: a zero vector normalises to zero; a zero quaternion to identity',
      () {
        expect(const Vec(0, 0, 0).normalized().x, 0);
        final q = const Quat(0, 0, 0, 0).normalized();
        expect([q.x, q.y, q.z, q.w], [0, 0, 0, 1]);
      },
    );
  });

  group('the vector and quaternion bindings', () {
    late Harness h;
    setUp(() {
      h = Harness();
      bindMathApi(h.vm, LuaObjects(h.vm));
    });

    test(
      'vectors: constructors, dot, cross, length, normalise, compare, project',
      () {
        h.run('''
        local a, b = Vector(1, 2, 3), Vector(4, 5, 6)
        local c = VectorCross(a, b)
        rec(VectorDot(a, b), c.x, c.y, c.z, VectorLength(Vector(3, 4)), VectorLengthSq(a))
        rec(Vector().x, Vector(7, 8).z, select("#", Vector(1, 2, 3, 4)))
        local n = VectorNormalize(Vector(0, 3, 4)); rec(math.floor(n.y * 10 + 0.5), math.floor(n.z * 10 + 0.5))
        local z = VectorNormalize(Vector(1, 1, 1), nil); rec(z.x, z.y, z.z)
        rec(VectorCompare(a, Vector(1, 2, 3)), VectorCompare(a, b), VectorDistance(a, Vector(1, 2, 7)))
        local p = VectorProject(Vector(2, 3, 0), Vector(1, 0, 0)); rec(p.x, p.y)
        rec(VectorDot({x = 1, y = 1, z = 1}, "1,2,3"))
      ''');
        expect(h.out, [
          '32 -3 6 -3 5 14',
          '0 0 4',
          '6 8',
          '0 0 0',
          'true false 4',
          '2 0',
          '6',
        ]);
      },
    );

    // Minecraft2.exe: a number n is the vector (n, n, n), and `+` and `-`
    // take what LuaToVector3 reads [ORACLE2 boot vector_number(2).txt].
    test('on Minecraft2.exe a number stands for (n, n, n)', () {
      final s2 = Harness(profile: LuaProfile.minecraft2);
      bindMathApi(s2.vm, LuaObjects(s2.vm), numbersAsVectors: true);
      s2.run('''
        local function v(x) return x.x .. "," .. x.y .. "," .. x.z end
        local V = Vector(1, 2, 3)
        rec(v(V + 0.5), v(0.5 + V), v(V - 0.5), v(0.5 - V))
        rec(v(V + "1,2,3"), v(V + {x = 1, y = 2}), v(VectorScale(0.5, 2)))
        rec(v(Vector(0.5)), VectorLength(2) > 3.46, v(VectorAdd(V, 0.5)))
        rec(pcall(function() return V + nil end))
        rec(pcall(function() return V + true end))
      ''');
      expect(s2.out, [
        '1.5,2.5,3.5 1.5,2.5,3.5 0.5,1.5,2.5 -0.5,-1.5,-2.5',
        '2,4,6 2,4,3 1,1,1',
        '0.5,0.5,0.5 true 1.5,2.5,3.5',
        "false test:6: bad argument #2 to '__add' (Vector3 expected, got nil)",
        "false test:7: bad argument #2 to '__add' (Vector3 expected, got boolean)",
      ]);
    });

    test('in-place forms change only Vector3 userdata', () {
      h.run('''
        local v, t = Vector(1, 0, 0), {x = 1, y = 0, z = 0}
        VectorScaleInPlace(v, 3); VectorScaleInPlace(t, 3)
        VectorAddInPlace(v, Vector(0, 1, 0))
        rec(v.x, v.y, t.x)
      ''');
      expect(h.out, ['3 1 1']);
    });

    test(
      'quaternions: identity, axis-angle in radians, truncation, composite, euler',
      () {
        h.run('''
        local i = Quaternion(); rec(i.x, i.y, i.z, i.w)
        local f = Quaternion(0.1, 0.2, 0.3, 0.9); rec(f.x, f.y, f.z, f.w)
        local q = Quaternion(Vector(0, 1, 0), math.pi)
        local fw = QuaternionGetForward(q); rec(math.floor(fw.z + 0.5))
        local c = QuaternionComposite(q, q); rec(math.floor(math.abs(c.w) + 0.5))
        local e = QuaternionGetEuler(Quaternion(Vector(1, 0, 0), 0.5)); rec(math.floor(e.x * 100 + 0.5))
        local r = MathRotateAroundAxis(Vector(0, 0, 1), Vector(0, 1, 0), 90); rec(math.floor(r.x + 0.5))
        rec(select("#", Quaternion(1, 2, 3)))
      ''');
        expect(h.out, ['0 0 0 1', '0 0 0 1', '-1', '1', '50', '1', '3']);
      },
    );
  });

  test('conjRotateDiffScaledInto is conj.rotate(a - b).scale(s), bits', () {
    final r = math.Random(7);
    double n() => r.nextInt(5) == 0 ? -0.0 : (r.nextDouble() - 0.5) * 40;
    final out = Float64List(3);
    for (var i = 0; i < 2000; i++) {
      final q = Quat(n(), n(), n(), n());
      final a = Vec(n(), n(), n()), b = Vec(n(), n(), n());
      final s = 1 / (r.nextDouble() * 0.05 + 0.001);
      final v = q.conj.rotate(a - b).scale(s);
      q.conjRotateDiffScaledInto(a, b, s, out);
      for (final (k, x) in [v.x, v.y, v.z].indexed) {
        expect(out[k], x);
        expect(out[k].isNegative, x.isNegative);
      }
      expect(Vec.lengthOf(out[0], out[1], out[2]), v.length);
    }
  });

  test('placeInto and toLocalInto match the object forms, bits', () {
    final r = math.Random(11);
    double n() => r.nextInt(5) == 0 ? -0.0 : (r.nextDouble() - 0.5) * 40;
    final out = Float64List(6);
    void same(double a, double b) {
      expect(a, b);
      expect(a.isNegative, b.isNegative);
    }

    for (var i = 0; i < 2000; i++) {
      final q = Quat(n(), n(), n(), n());
      final p = Vec(n(), n(), n()), v = Vec(n(), n(), n());
      final placed = p + q.rotate(v);
      final centre = (v + p).scale(0.5);
      Vec.centreInto(p, v, out, 0);
      same(out[0], centre.x);
      same(out[1], centre.y);
      same(out[2], centre.z);
      final turned = q.conj.rotate(v);
      q.conjRotateInto(v.x, v.y, v.z, out, 0);
      same(out[0], turned.x);
      same(out[1], turned.y);
      same(out[2], turned.z);
      final local = q.conj.rotate(v - p);
      q
        ..placeInto(p, v.x, v.y, v.z, out, 0)
        ..toLocalInto(p, v.x, v.y, v.z, out, 3);
      same(out[0], placed.x);
      same(out[1], placed.y);
      same(out[2], placed.z);
      same(out[3], local.x);
      same(out[4], local.y);
      same(out[5], local.z);
    }
  });
}
