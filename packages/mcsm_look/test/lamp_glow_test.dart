import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/lamp_glow.dart';
import 'package:mcsm_look/src/render/lighting/lamp_halo.dart';
import 'package:test/test.dart';

/// A material with a glowing part that agents drive by the keys `strength` and
/// `colour`.
LookMaterial _material({double strength = 0}) => readLookMaterial({
  'extensions': {
    'MCSM_material': {
      'effect': 'mesh_clustered',
      'surface': 'standard',
      'lightingModel': 'phong',
      'parameters': {
        'emissiveIntensity': strength,
        'emissiveColor': [0.0, 1.0, 0.19],
      },
      'runtime': {'emissiveIntensity': 'strength', 'emissiveColor': 'colour'},
    },
  },
}, {})!;

SceneAgent _agent(
  Map<String, Object?> keys, {
  Float32List? Function(List<String>)? bones,
}) => SceneAgent(
  name: 'gauntlet',
  keys: (k) => keys[k],
  position: const [0, 0, 0],
  rotation: const [0, 0, 0, 1],
  world: Float32List(16),
  bones: bones,
);

/// The vertices of a puff that faces z, half as wide as [half].
Float32List _puff(List<double> at, double half, List<double> rgba) {
  final out = Float32List(6 * 18);
  const corners = [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)];
  for (final (i, (x, y)) in corners.indexed) {
    out
      ..[i * 18] = at[0] + x * half
      ..[i * 18 + 1] = at[1] + y * half
      ..[i * 18 + 2] = -at[2]
      ..setAll(i * 18 + 10, rgba);
  }
  return out;
}

void main() {
  test('a material that does not glow gives no light', () {
    final glow = LampGlow(_material())..read(_agent(const {}));
    expect(glow.level, 0);
    glow.read(_agent(const {'strength': 0.0}));
    expect(glow.level, 0);
  });

  test('a glow gives its strength and its colour', () {
    final glow = LampGlow(_material())..read(_agent(const {'strength': 0.5}));
    expect(glow.level, closeTo(0.5, 1e-9));
    // The material's own colour is linear light.
    expect(glow.hue[0], 0);
    expect(glow.hue[1], 1);
    expect(glow.hue[2], closeTo(0.47, 0.01));
    glow.read(
      _agent(const {
        'strength': 1,
        'colour': [1.0, 0.5, 0.0, 1.0],
      }),
    );
    expect(glow.hue, [1, 0.5, 0]);
    // A flash stays within a lamp's reach.
    glow.read(_agent(const {'strength': 50.0}));
    expect(glow.level, 2);
  });

  test('a black glow gives no light', () {
    final glow = LampGlow(_material(strength: 1))
      ..read(
        _agent(const {
          'colour': [0.0, 0.0, 0.0, 1.0],
        }),
      );
    expect(glow.level, 0);
  });

  test('the light of a thing in a hand moves with its joints', () {
    // One joint moves by 2 along x and one by 4 along y.
    final rows = Float32List.fromList(
      [
        ...[1, 0, 0, 2, 0, 1, 0, 0, 0, 0, 1, 0],
        ...[1, 0, 0, 0, 0, 1, 0, 4, 0, 0, 1, 0],
      ].cast<num>().map((x) => x.toDouble()).toList(),
    );
    final out = Float32List(3);
    posedPoint(
      _agent(const {}, bones: (_) => rows),
      const ['a', 'b'],
      Float32List.fromList([1, 1, 1]),
      out,
    );
    expect(out, [2, 3, 1]);
  });

  test('a halo gives a light in its colour while its puffs shine', () {
    final sum = Float64List(7);
    const green = [0.1, 1.0, 0.1];
    expect(sumPuffs(Float32List(0), 0, sum), isFalse);
    expect(sumPuffs(_puff([1, 2, 3], 0.25, [...green, 0]), 1, sum), isFalse);
    // Without a size, as a halo that the story has turned off.
    expect(sumPuffs(_puff([1, 2, 3], 0, [...green, 1]), 1, sum), isFalse);
    expect(sumPuffs(_puff([1, 2, 3], 0.25, [...green, 1]), 1, sum), isTrue);
    expect(sum.sublist(0, 3), [
      for (final x in [1, 2, 3]) closeTo(x, 1e-5),
    ]);
    expect(sum[4], closeTo(1, 1e-5));
    expect(sum[3], closeTo(0.1, 1e-5));
    // A larger puff gives more.
    sumPuffs(_puff([1, 2, 3], 0.5, [...green, 1]), 1, sum);
    expect(sum[4], closeTo(4, 1e-5));
  });
}
