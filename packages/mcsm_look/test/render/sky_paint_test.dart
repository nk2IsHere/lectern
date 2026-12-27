import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

SkyPaint _sky({
  double share = 1,
  double halo = 0,
  double haze = 0,
  bool clouds = true,
  String scene = '',
  double sceneLight = 0,
  List<double> disc = const [1, 1, 1],
}) => SkyPaint(
  scene: scene,
  sceneLight: sceneLight,
  zenith: const [0.1, 0.2, 0.6],
  horizon: const [0.4, 0.5, 0.8],
  blend: 0.25,
  share: share,
  haze: haze,
  haloStrength: halo,
  clouds: clouds,
  disc: disc,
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
    final sky = _sky(halo: 2, haze: 0.001)..aim(0, 0.6, 0.8, shown: true);
    expect(sky.values[17], closeTo(0.6, 1e-6));
    expect(sky.values[18], closeTo(0.8, 1e-6));
    expect(sky.values[19], 2);
    sky.aim(0, 0.6, 0.8, shown: false);
    expect(sky.values[17], closeTo(0.6, 1e-6));
    expect(sky.values[19], 0);
  });

  test("the scene's own disc goes where the dome draws one or none", () {
    final square = SkyPaint.members.indexOf('cloudShade') * 4 + 3;
    final own = _sky()..aim(0, 1, 0, shown: true);
    expect((own.hidesDisc, own.values[square]), (false, 0));
    own.aim(0, 1, 0, shown: true, placed: true);
    expect((own.hidesDisc, own.values[square] > 0), (true, true));
    final evening = _sky(disc: [0, 0, 0], halo: 1)
      ..aim(0, 1, 0, shown: true, placed: true);
    expect((evening.hidesDisc, evening.values[square]), (true, 0));
    expect(evening.values[19], 0);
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

  test("the scene's fog takes the hue of the horizon by the share", () {
    final kept = [0.3, 0.3, 0.3], blue = [0.3, 0.3, 0.3];
    _sky(share: 0).tintFog(kept);
    expect(kept, [0.3, 0.3, 0.3]);
    _sky().tintFog(blue);
    expect(blue[2], greaterThan(blue[0]));
    expect(0.3 * blue[0] + 0.59 * blue[1] + 0.11 * blue[2], closeTo(0.3, 1e-6));
  });

  test('the sky follows the light that the scene gives its own dome', () {
    double zenith(SkyPaint sky) {
      sky.aim(0, 1, 0, shown: true);
      return sky.values[2];
    }

    final sky = _sky(scene: 'night falls');
    expect(zenith(sky), closeTo(0.6, 1e-6));
    expect(sky.light, closeTo(1, 1e-9));
    for (var k = 0; k < 10; k++) {
      sky.takeLight(0.3, 0.4, 0.7, step: 0.1);
    }
    expect(zenith(sky), closeTo(0.6, 1e-6));
    sky.takeLight(0.03, 0.04, 0.07, step: 0.1);
    expect(zenith(sky), closeTo(0.06, 1e-6));
    // The next object for the scene knows its opening.
    final again = _sky(scene: 'night falls')
      ..takeLight(0.15, 0.2, 0.35, step: 0.1);
    expect(zenith(again), closeTo(0.3, 1e-6));
    // A sky with a light of its own does not ask how the scene opened.
    for (final opening in [0.0, 1.0]) {
      final fixed = _sky(scene: 'saved at $opening', sceneLight: 0.2)
        ..takeLight(opening, opening, opening, step: 1)
        ..takeLight(0.1, 0.1, 0.1, step: 0.1);
      expect(zenith(fixed), closeTo(0.3, 1e-6));
      expect(fixed.light, closeTo(0.5, 1e-9));
    }
    // A scene that opens dark is dark.
    final dark = _sky(scene: 'dark')..takeLight(0, 0, 0, step: 0.1);
    expect(zenith(dark), 0);
    expect(dark.lightless, isTrue);
    dark.takeLight(0.3, 0.3, 0.3, step: 0.1);
    expect(dark.lightless, isFalse);
    // A weak light at the opening does not dim the mood's sky.
    final weak = _sky(scene: 'weak')..takeLight(0.02, 0.02, 0.02, step: 0.1);
    expect(zenith(weak), closeTo(0.6, 1e-6));
  });
}
