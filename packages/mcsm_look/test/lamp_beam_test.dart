import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/lamp_budget.dart';
import 'package:mcsm_look/src/render/lighting/lamp_beam.dart';
import 'package:test/test.dart';

/// A beam of 60 units over the ground with the reach 8.
final class _Beam extends EnvLight with LampShare {
  _Beam()
    : super(
        name: 'beam',
        mobility: LightMobility.moveable,
        position: const [0, 30, 0],
        axisX: const [1, 0, 0],
        axisY: const [0, 1, 0],
        axisZ: const [0, 0, 1],
        colour: const [0, 1, 0, 1],
        intensity: 2,
        radius: 38,
      );
  @override
  List<double> get column => const [0, 30, 0];
  @override
  double get columnReach => 8;
}

void main() {
  const low = [0.0, 0.0, 0.0], way = [0.0, 60.0, 0.0];

  test('a beam goes from the lower to the upper end of its mesh', () {
    final p = beamPlaces([-0.2, 0, -0.2, 0.2, 61, 0.2]);
    expect(p.sublist(0, 3), [closeTo(0, 1e-6), 0, closeTo(0, 1e-6)]);
    expect(p.sublist(3, 6), [0, 61, 0]);
  });

  test('a beam is as near to a wall beside its upper part as to one below', () {
    for (final y in [1.0, 30.0, 59.0]) {
      expect(beamDistance2(low, way, 3, y, 0), closeTo(9, 1e-9));
    }
    // It ends with its mesh.
    expect(beamDistance2(low, way, 0, 64, 0), closeTo(16, 1e-9));
    expect(beamDistance2(low, way, 0, -2, 0), closeTo(4, 1e-9));
  });

  test('a view that shows the upper part of a beam takes its light', () {
    // All planes but one leave the place alone. This one shows what is above.
    Float64List above(double y) => Float64List(24)
      ..[1] = 1
      ..[3] = -y
      ..[7] = 1
      ..[11] = 1
      ..[15] = 1
      ..[19] = 1
      ..[23] = 1;
    expect(beamInView(above(50), low, way, 8), isTrue);
    expect(beamInView(above(67), low, way, 8), isTrue);
    expect(beamInView(above(69), low, way, 8), isFalse);
  });

  test('the light list gives a beam to the look alone', () {
    final members = {
      for (final (i, name) in [
        'sLightEnvPositionData',
        'sLightEnvDirectionData',
        'sLightEnvColorData',
        'sLightEnvShadowViewportData',
        'sLightEnvShadowMatrixData',
      ].indexed)
        name: (type: 3, count: i == 4 ? 256 : 128, offset: i * 512),
    };
    final frame = buildLightFrame(
      lights: [_Beam()],
      viewPlanes: [List.filled(24, 0.0)..fillRange(0, 24, 0)],
    );
    expect(frame.records, hasLength(1));
    final bytes = lightEnvDataHigh(members, frame);
    final f = Float32List.sublistView(bytes), w = Uint32List.sublistView(bytes);
    expect(f.sublist(0, 3), [0, 30, 0]);
    expect(f.sublist(512, 515), [0, 30, 0]);
    // One over the reach and the strength as halves.
    expect(w[515], floatToHalf(1 / 8) | floatToHalf(2) << 16);
    // The programs of the game see a light without strength.
    expect(w[1024 + 2], 0);
  });

  test("a tint changes the scene's own lamps alone", () {
    final members = {
      for (final (i, name) in [
        'sLightEnvPositionData',
        'sLightEnvDirectionData',
        'sLightEnvColorData',
        'sLightEnvShadowViewportData',
        'sLightEnvShadowMatrixData',
      ].indexed)
        name: (type: 3, count: i == 4 ? 256 : 128, offset: i * 512),
    };
    Uint32List of(EnvLight l, {List<double>? tint}) {
      final frame = buildLightFrame(
        lights: [l],
        viewPlanes: [List.filled(24, 0.0)],
      );
      return Uint32List.sublistView(
        lightEnvDataHigh(members, frame, tint: tint),
      );
    }

    int byte(Uint32List w, int i) => w[1024] >> (8 * i) & 0xff;
    EnvLight light(int groups) => EnvLight(
      name: 'light',
      position: const [0, 0, 0],
      axisX: const [1, 0, 0],
      axisY: const [0, 1, 0],
      axisZ: const [0, 0, 1],
      radius: 5,
      groups: groups,
    );
    final lamp = light(1);
    final plain = of(lamp), cold = of(lamp, tint: const [0.5, 1, 2]);
    // The strongest channel keeps the whole byte. The roots of the factors
    // are in the bytes, since the shader squares them.
    expect([byte(cold, 0), byte(cold, 1), byte(cold, 2)], [63, 127, 255]);
    expect(cold[1026] & 0xffff, floatToHalf(4 * lamp.intensity));
    expect(of(lamp, tint: const [1, 1, 1]), plain);
    // A light of the sky's group and the look's own lamps stay.
    final sky = light(4);
    expect(of(sky, tint: const [0, 0, 1]), of(sky));
    expect(of(_Beam(), tint: const [0, 0, 1]), of(_Beam()));
  });

  test('a wall beside a beam has the same light at every height', () {
    // `beamPoint` of the shader in Dart.
    List<double> point(List<double> p, List<double> side) {
      final glsl = File(
        '../mcsm_look_scene/shaders/effects/bodies/lamp_beam.glsl',
      ).readAsStringSync();
      expect(
        glsl,
        contains('clamp(along + away * dot(side, axis), 0.0, size)'),
      );
      final away = math.sqrt(p[0] * p[0] + p[2] * p[2]);
      return [0, (p[1] + away * side[1]).clamp(0, 60).toDouble(), 0];
    }

    expect(point([3, 40, 0], const [-1, 0, 0]), [0, 40, 0]);
    expect(point([3, 5, 0], const [-1, 0, 0]), [0, 5, 0]);
    // A floor takes the light from above.
    expect(point([3, 0, 0], const [0, 1, 0]), [0, 3, 0]);
  });
}
