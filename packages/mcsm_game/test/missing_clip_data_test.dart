@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Some voice lines have no movement of the mouth. The game asks for its clip as
/// the line begins, and the step does not wait for a folder of thousands of files.
void main() {
  final slice = convertedSlice('ep105_male', season: 's1');
  final skip = Directory(slice).existsSync() ? false : 'no slice at $slice';

  test('a line without a mouth reads no folder in its step', () {
    final g = GameSession(slice, timeSeed: fixedTimeSeed, log: (_) {});
    addTearDown(g.dispose);
    g.bootDebugEntry(g.bootEpisodeSet, 'JungleFortressNight', null);
    for (var i = 0; i < 4; i++) {
      g.tick(1 / 60);
    }
    final had = sliceListings;
    expect(g.slice.clip('skM1_jesse', '367407961.anm'), isNull);
    expect(g.slice.clip('skM1_petra', '367407975.anm'), isNull);
    expect(sliceListings, had);
  }, skip: skip);
}
