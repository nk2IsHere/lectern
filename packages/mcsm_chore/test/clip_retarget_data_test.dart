@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  final path =
      Platform.environment['MCSM_SLICE_S2'] ??
      convertedSlice('ep203', season: 's2');
  final skip = File('$path/manifest.json').existsSync()
      ? false
      : 'no slice at $path';
  const attack = 'skM1_petraHoldSwordCombat_attackA.anm';

  test('a clip converted for Petra, retargeted to Jesse, is his own', () {
    final s = SliceIndex(path);
    final own = s.clip('skM1_jesse201', attack)!;
    final sk = s.skeleton('skM1_jesse201')!;
    final petra = s.clip('skM1_petra201', attack)!;
    final moved = retargetClip(
      petra,
      sk.names,
      [for (final j in sk.joints) j.rest],
      [for (final j in sk.joints) j.animTranslationScale],
    );
    expect(moved.pose.keys.toSet(), own.pose.keys.toSet());
    var worst = 0.0;
    for (final joint in own.pose.keys) {
      for (var t = 0.0; t <= own.length; t += 0.1) {
        final a = own.sample(joint, t)!, b = moved.sample(joint, t)!;
        worst = [
          worst,
          (a.translation - b.translation).length,
          (a.rotation - b.rotation).length,
        ].reduce((x, y) => x > y ? x : y);
      }
    }
    expect(worst, lessThan(1e-6));
  }, skip: skip);

  test('a Lua-picked fighter plays a clip the slicer bound elsewhere', () {
    final s = SliceIndex(path);
    expect(
      File(
        sliceFile(
          path,
          'animations/skM1_jack203/${attack.replaceAll('.anm', '.glb')}',
        ),
      ).existsSync(),
      isFalse,
    );
    final jack = s.clip('skM1_jack203', attack)!;
    expect(jack.pose, isNotEmpty);
    expect(s.retargetGaps, isEmpty);
  }, skip: skip);
}
