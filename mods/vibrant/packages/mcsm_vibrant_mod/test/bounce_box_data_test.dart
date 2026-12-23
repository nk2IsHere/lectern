@Tags(['slicedata'])
library;

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The width of the cells of large scenes by their files, which every start and
/// both faces of Jesse share.
void main() {
  const cells = {
    ('ep201', 's2', 'adv_beaconTown'): 0.5,
    ('ep201', 's2', 'adv_beaconTownAlley'): 0.5,
    ('ep201', 's2', 'adv_seaTempleOcean'): 2.0,
    ('ep101', 's1', 'adv_templeHub'): 0.5,
    ('ep104', 's1', 'adv_farlandsMazeExterior'): 0.5,
  };
  for (final MapEntry(key: (episode, season, scene), :value) in cells.entries) {
    final folder = convertedSlice('${episode}_male', season: season);
    final skip = sliceGameFile(folder, 'scenes/$scene.fscene') != null
        ? false
        : 'no $scene at $folder';
    test('$scene has cells of $value units', () {
      final most = VibrantBounce.medium.cells;
      final b = playedBox(scenePlaces(folder, scene), most)!;
      expect(
        BounceGrid.cellOf(b[3] - b[0], b[4] - b[1], b[5] - b[2], most),
        value,
      );
      final other = convertedSlice('${episode}_female', season: season);
      if (sliceGameFile(other, 'scenes/$scene.fscene') == null) return;
      expect(playedBox(scenePlaces(other, scene), most), b);
    }, skip: skip);
  }
}
