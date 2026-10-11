import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'lighting_test.dart' show light;

void main() {
  test('the band fit matches specfit.py (0x668ce0 → 0x668ba0)', () {
    void check(double p, double a, double b, double t) {
      final f = specularBand(p);
      expect(f.a, closeTo(a, 1e-5), reason: 'A, P=$p');
      expect(f.b, closeTo(b, 1e-5), reason: 'B, P=$p');
      expect(f.toon, closeTo(t, 1e-5), reason: 'toon, P=$p');
    }

    check(20, 1.136544, -0.136544, 0.870551);
    check(40, 1.332031, -0.332031, 0.933033);
    check(8, 1, 0, 0.707107);
    check(4, 1, 0, 0.5);
  });

  test('specular lanes: final × fade × Light Intensity Specular in lane 3 − i; '
      'LRE §2.5 zeroes only the diffuse colour of an unlit slot', () {
    final a = light('a', color: Vector4(1, 0.5, 0.25, 1))
      ..specularIntensity = 0.5;
    final b = light('b')..specularIntensity = 1;
    final o = ObjectLighting(
      [LightSlot(a, 0.5, lit: true), LightSlot(b, 1, lit: false)],
      [for (var k = 0; k < 9; k++) Vector3.zero()],
      Vector3.zero(),
      null,
      false,
    );
    final m = packLighting(o);
    expect(m['light_sr']!.w, closeTo(1 * 0.5 * 0.5, 1e-6));
    expect(m['light_sg']!.w, closeTo(0.5 * 0.5 * 0.5, 1e-6));
    expect(m['light_sr']!.z, closeTo(1, 1e-6));
    expect(m['light_r']!.z, 0);
  });

  test('specular constants: colour remap and intensity (the treehouse water: '
      '0.5, P 20, reflectivity 0.5); the variant needs a lit slot with '
      'specular intensity, a non-black colour and an intensity (RF5)', () {
    final agent = AgentLook.read('W', (a, k) => null);
    final spec = specularParams(
      materialColor: Vector4(0.5, 0.5, 0.5, 1),
      power: 20,
      reflectivity: 0.5,
      agent: agent,
    );
    expect(spec.color.x, closeTo(0.5 * 0.765625 - 0.015625, 1e-9));
    expect(spec.intensity, closeTo(0.5, 1e-9));
    expect(spec.a, closeTo(1.136544, 1e-5));

    final lit = ObjectLighting(
      [LightSlot(light('p'), 1, lit: true)],
      [for (var k = 0; k < 9; k++) Vector3.zero()],
      Vector3.zero(),
      null,
      false,
    );
    final empty = ObjectLighting(
      const [],
      [for (var k = 0; k < 9; k++) Vector3.zero()],
      Vector3.zero(),
      null,
      false,
    );
    expect(specularOn(spec, lit), isTrue);
    expect(specularOn(spec, empty), isFalse);
    final black = specularParams(
      materialColor: Vector4(0, 0, 0, 1),
      power: 20,
      reflectivity: 0.5,
      agent: agent,
    );
    expect(specularOn(black, lit), isFalse);
    final off = specularParams(
      materialColor: Vector4(0.5, 0.5, 0.5, 1),
      power: 20,
      reflectivity: 0,
      agent: agent,
    );
    expect(specularOn(off, lit), isFalse);
  });
}
