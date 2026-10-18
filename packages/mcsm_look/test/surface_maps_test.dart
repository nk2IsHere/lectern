import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('envUv: R = 2(N·V)N − V, uv = R.xy·(0.5, −0.5) + 0.5 (ps 655)', () {
    // Looking straight down at an up-facing surface reflects straight up:
    // the top centre of the map (the sky).
    final up = envUv(Vector3(0, 1, 0), Vector3(0, 1, 0));
    expect(up.x, closeTo(0.5, 1e-6));
    expect(up.y, closeTo(0, 1e-6));
    // Head-on at a wall facing +Z: R = +Z, the map's centre.
    final c = envUv(Vector3(0, 0, 1), Vector3(0, 0, 1));
    expect(c.x, closeTo(0.5, 1e-6));
    expect(c.y, closeTo(0.5, 1e-6));
    // Only R.xy is read: mirroring z (our frame ↔ Telltale's) changes
    // nothing.
    final n = Vector3(0.3, 0.4, 0.866).normalized();
    final v = Vector3(-0.2, 0.5, 0.84).normalized();
    final a = envUv(n, v);
    final b = envUv(Vector3(n.x, n.y, -n.z), Vector3(v.x, v.y, -v.z));
    expect(a.x, closeTo(b.x, 1e-6));
    expect(a.y, closeTo(b.y, 1e-6));
  });

  test('envTerm: env.rgb × env(uv).a × sMaterialSpecularIntensity', () {
    final t = envTerm(Vector3(0.5, 0.25, 1), 0.5, 0.2);
    expect(t.x, closeTo(0.05, 1e-6));
    expect(t.z, closeTo(0.1, 1e-6));
  });

  test('bumpedNormal: a flat texel (g = 1, a = b = 0.5) keeps N', () {
    final n = bumpedNormal(
      normal: Vector3(0, 1, 0),
      tangent: Vector3(1, 0, 0),
      sign: 1,
      texel: Vector4(1, 1, 0.5, 0.5),
      depth: 1.56,
    );
    expect(n.y, closeTo(1, 1e-6));
  });

  test('bumpedNormal: the tangent row carries 1/√2, the bitangent 1/2 (the '
      'vertex shader normalises (T, w) as a 4-vector)', () {
    const b = 1.56;
    // a = 1 (bitangent +1 step), z = 0.5, g = 0.5: n ∝ b·B/2.
    final nb = bumpedNormal(
      normal: Vector3(0, 1, 0),
      tangent: Vector3(1, 0, 0),
      sign: 1,
      texel: Vector4(1, 0.5, 0.5, 1),
      depth: b,
    );
    // B = (N × T)·w = (0, 1, 0) × (1, 0, 0) = (0, 0, −1).
    expect(nb.z, closeTo(-1, 1e-6));
    // z = 1, g = 1: n ∝ b·T/√2 + N.
    final nt = bumpedNormal(
      normal: Vector3(0, 1, 0),
      tangent: Vector3(1, 0, 0),
      sign: 1,
      texel: Vector4(1, 1, 1, 0.5),
      depth: b,
    );
    expect(nt.x / nt.y, closeTo(b / math.sqrt(2), 1e-6));
  });

  test('lightmapBump: flat texel → sat(0.57735) (ps 1175)', () {
    expect(lightmapBump(Vector4(1, 1, 0.5, 0.5), 1.56), closeTo(0.57735, 1e-6));
  });
}
