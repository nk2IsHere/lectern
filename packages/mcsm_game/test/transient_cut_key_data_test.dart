@Tags(['slicedata'])
library;

import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A transient key that a cut of a chore registers holds until the chore goes,
/// also while the cut gives nothing. The agent then takes its Location Info.
void main() {
  const bottle = 'obj_bottleIvorBad';
  final slice = convertedSlice('ep101_male', season: 's1');

  GameSession session() =>
      GameSession(slice, timeSeed: fixedTimeSeed, dt: 1 / 30, log: (_) {})
        ..controls.focused = true;

  GameSession backstage() {
    final g = session();
    g.bootDebugEntry(g.bootEpisodeSet, 'TownFairHallBackstage', null);
    while (g.runtime.time < 3) {
      g.tick();
    }
    g.lua.sm.doString('''
      zzChore = ChorePlay("env_townFairHallBackstage_cs_fancyPotion_7.chore", 200)
      ControllerSetTime(zzChore, 10)
    ''');
    return g
      ..tick()
      ..tick();
  }

  List<double> place(GameSession g) => [
    ...g.runtime.world.worldOf(bottle).storage,
  ];

  test("Axel's bottle stands at its Location Info after the chore "
      '[ORACLE ep101 Backstage cs_fancyPotion_7]', () {
    final g = backstage();
    void at(double x, double y, double z) {
      final w = g.runtime.world.worldOf(bottle).storage;
      expect(w[12], closeTo(x, 1e-3));
      expect(w[13], closeTo(y, 1e-3));
      expect(w[14], closeTo(z, 1e-3));
    }

    at(-19.574, 1.002, 0.282);
    for (var i = 0; i < 45; i++) {
      g.tick();
    }
    at(-19.217, 1.002, 0.044);
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');

  test('a session restored in the middle of the chore keeps the held key', () {
    final g = backstage(), reg = gameSnapRegistry();
    final taken = <(int, Uint8List)>[], places = <List<double>>[];
    for (var i = 0; i < 45; i++) {
      if (i % 9 == 0) taken.add((i, g.writeSnapshot(reg)));
      g.tick();
      places.add(place(g));
    }
    expect(places.last[12], closeTo(-19.217, 1e-3));
    expect(places.last[14], closeTo(0.044, 1e-3));
    for (final (from, bytes) in taken) {
      final r = session()..readSnapshot(reg, bytes);
      for (var i = from; i < 45; i++) {
        r.tick();
        expect(place(r), places[i], reason: 'tick $i, restored at $from');
      }
    }
  }, skip: SliceOverlays.playable(slice) ? false : 'no slice');
}
