@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

void main() {
  final dir = Directory('$slicePath/animations');
  final skip = dir.existsSync() ? false : 'no slice at $slicePath';

  test("Jesse's HoldSword idle: 42 pose joints, no #root layer", () {
    final c = Clip.load('${dir.path}/skM1_jesse/skM1_idle_jesseHoldSword.glb');
    expect(c.pose, hasLength(42));
    expect(c.additive, isEmpty);
    expect(c.length, closeTo(2.6667, 1e-3));
  }, skip: skip);

  test("Olivia's 367345665 mouth-shape track", () {
    final c = Clip.load('${dir.path}/skM1_olivia/367345665.glb');
    final mouth = c.properties['adabdb16901a7989']!.values;
    expect(mouth.step(0), 'U');
    expect(mouth.step(0.2), 'Default');
  }, skip: skip);

  test('every slice clip loads and samples finite values', () {
    var clips = 0, tracks = 0;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.glb')) continue;
      final c = Clip.load(f.path);
      clips++;
      for (final additive in [false, true]) {
        for (final j in (additive ? c.additive : c.pose).keys) {
          final v = c.sample(j, c.length / 2, additive: additive)!;
          tracks++;
          expect(
            [
              ...v.rotation.storage,
              ...v.translation.storage,
            ].every((x) => x.isFinite),
            isTrue,
            reason: '${f.path} $j',
          );
        }
      }
      expect(c.boneScale.length, c.joints.length, reason: f.path);
    }
    // 3g-r1: + the Procedural_LookAt axis clips (eyes for Jesse, Olivia,
    // Reuben; head axes for skeletons reached only through look-at).
    // 4d re-slice: + the clips of the chores the game's Lua names.
    // 2026-10-31 re-slice (a253673d): + the clips the Ep102-108 work
    // binds (Lua prop-callback/style/remap clips, crafting, credits).
    expect(clips, 3379);
    expect(tracks, greaterThan(10000));
  }, skip: skip);
}
