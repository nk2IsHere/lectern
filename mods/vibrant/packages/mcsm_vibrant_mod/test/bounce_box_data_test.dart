@Tags(['slicedata'])
library;

import 'package:mcsm_look/mcsm_look.dart' show scenePlaces;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The boxes of the table, whose cells have the same width at every start.
void main() {
  double cellOf(List<num> b) => BounceGrid.cellOf(
    (b[3] - b[0]).toDouble(),
    (b[4] - b[1]).toDouble(),
    (b[5] - b[2]).toDouble(),
    VibrantBounce.medium.cells,
  );

  test('large scenes keep the width of their cells', () {
    expect(cellOf(bounceBoxes['adv_beaconTown']!), 0.5);
    expect(cellOf(bounceBoxes['adv_beaconTownAlley']!), 0.5);
    expect(cellOf(bounceBoxes['adv_wonderlandHub']!), 1);
    expect(cellOf(bounceBoxes['adv_seaTempleOcean']!), 2);
    for (final MapEntry(:key, value: b) in bounceBoxes.entries) {
      expect(b, hasLength(6), reason: key);
      expect(cellOf(b), lessThanOrEqualTo(2), reason: key);
      for (var a = 0; a < 3; a++) {
        expect(b[a], lessThan(b[a + 3]), reason: key);
      }
    }
  });

  final slice = convertedSlice('ep201_male', season: 's2');
  final skip = sliceGameFile(slice, 'scenes/adv_beaconTown.fscene') != null
      ? false
      : 'no Beacon Town at $slice';
  test('the box of a scene holds the middle of its agents', () {
    final played = playedBox(scenePlaces(slice, 'adv_beaconTown'))!;
    final b = bounceBoxes['adv_beaconTown']!;
    for (var a = 0; a < 3; a++) {
      expect((played[a] + played[a + 3]) / 2, inInclusiveRange(b[a], b[a + 3]));
    }
  }, skip: skip);
}
