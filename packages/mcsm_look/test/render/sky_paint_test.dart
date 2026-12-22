import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

SkyPaint _sky({
  double share = 1,
  double halo = 0,
  double haze = 0,
  bool clouds = true,
}) => SkyPaint(
  zenith: const [0.1, 0.2, 0.6],
  horizon: const [0.4, 0.5, 0.8],
  blend: 0.25,
  share: share,
  haze: haze,
  haloStrength: halo,
  clouds: clouds,
);

void main() {
  final body = File('$effectsDir/bodies/look_sky.glsl').readAsStringSync();

  test('the block has the rows of its values in their order', () {
    final block = body.substring(
      body.indexOf('uniform LookSky {'),
      body.indexOf('skyBlock;'),
    );
    expect([
      for (final m in RegExp(r'vec4 (\w+);').allMatches(block)) m[1],
    ], SkyPaint.members);
  });

  test('the stages name the parts by their numbers', () {
    const names = {
      'DOME': SkyPart.dome,
      'CLOUDS': SkyPart.clouds,
      'DISC': SkyPart.disc,
    };
    for (final file in ['mesh_sky', 'mesh_sky_display']) {
      final text = File('$effectsDir/mesh/$file.frag').readAsStringSync();
      final found = RegExp(r'const float (\w+) = (\d)\.0;').allMatches(text);
      final parts = found.where((m) => names.containsKey(m[1]));
      expect(parts, hasLength(2), reason: file);
      for (final m in parts) {
        expect(int.parse(m[2]!), names[m[1]]!.index, reason: '$file ${m[1]}');
      }
    }
  });

  test("the look's folder holds the same body", () {
    final copy = File(
      '../../mods/vibrant/packages/mcsm_vibrant_mod/shaders/Vibrant/bodies/'
      'look_sky.glsl',
    );
    expect(copy.readAsStringSync(), body);
  });

  test('a disc that does not show has no halo and keeps its side', () {
    final sky = _sky(halo: 2, haze: 0.001)
      ..aim(0, 0.6, 0.8, shown: true, fades: true);
    expect(sky.values[17], closeTo(0.6, 1e-6));
    expect(sky.values[18], closeTo(0.8, 1e-6));
    expect(sky.values[19], 2);
    expect(sky.values[35], 1);
    sky.aim(0, 0.6, 0.8, shown: false, fades: false);
    expect(sky.values[17], closeTo(0.6, 1e-6));
    expect(sky.values[19], 0);
    expect(sky.values[35], 0);
  });

  test('a sky without a share keeps the shipped clouds, disc and stars', () {
    final sky = _sky(share: 0, halo: 1, clouds: false);
    expect(sky.paints(SkyPart.dome), isTrue);
    for (final part in [SkyPart.clouds, SkyPart.disc, SkyPart.stars]) {
      expect(sky.paints(part), isFalse, reason: '$part');
    }
    expect(_sky().paints(SkyPart.none), isFalse);
    expect(_sky().paints(SkyPart.clouds), isTrue);
  });

  test("the scene's fog takes the colour of the horizon by the share", () {
    expect(_sky(share: 0).fogOf(0, 0.3), closeTo(0.3, 1e-9));
    // 0.8 of linear light in display values.
    expect(_sky().fogOf(2, 0.3), closeTo(0.9035, 1e-3));
  });
}
