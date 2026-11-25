@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

Map<String, Object?> _json(String rel) =>
    jsonDecode(File(sliceFile(slicePath, rel)).readAsStringSync())
        as Map<String, Object?>;

/// The `.particle` samples and the treehouse torches' keys on the slice's
/// records.
void main() {
  final skip = File('$slicePath/manifest.json').existsSync()
      ? false
      : 'no slice at $slicePath';

  test('the torch flame shrinks along its first curve (0.766 at mid-life)', () {
    final c = ParticleCurves.fromJson(
      _json('particles/fx_fireTorchEmitter.particle.json'),
    );
    expect(c.animations, hasLength(2));
    final out = Float32List(12);
    c.animations[0].sample(512 / 1023, out);
    expect(out[4], closeTo(0.7662, 1e-3));
    expect(out[7], closeTo(0.7662, 1e-3));
    c.animations[0].sample(1, out);
    expect(out[4], closeTo(0.300, 2e-3));
  }, skip: skip);

  test('smoke: one 8-frame strip, alpha in and out over life', () {
    final s = SpriteDef.fromJson(_json('json/sprite/fx_smoke.sprite.json'));
    expect(s.texture, 'fx_mcSmoke.png');
    expect((s.columns, s.rows), (8, 1));
    expect(s.blendMode, 1);
    expect(s.animations.single.count, 8);
    final c = ParticleCurves.fromJson(
      _json('particles/fx_smoke.particle.json'),
    );
    final out = Float32List(12);
    c.animations.single.sample(0, out);
    expect(out[11], closeTo(0, 1e-3));
    c.animations.single.sample(0.3, out);
    expect(out[11], closeTo(1, 1e-3));
    c.animations.single.sample(1, out);
    expect(out[11], closeTo(0, 1e-3));
  }, skip: skip);
}
