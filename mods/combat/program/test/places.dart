// The places of free fights for the tests.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'street.dart';

typedef Place = ({String slice, String season, String script, String dialog});

const horde = (
      slice: 'ep105_male',
      season: 's1',
      script: 'JungleFortressNight',
      dialog: 'env_jungleFortressNight.dlog',
    ),
    wilderness = (
      slice: 'ep101_male',
      season: 's1',
      script: 'Wilderness',
      dialog: 'env_wilderness.dlog',
    ),
    town = (
      slice: 'ep202_male',
      season: 's2',
      script: 'BeaconTownRebuilt',
      dialog: 'env_beaconTownRebuilt.dlog',
    ),
    cave = (
      slice: 'ep204_male',
      season: 's2',
      script: 'UnderneathXaraTown',
      dialog: 'env_underneathXaraTown_return.dlog',
    );

/// Why a test in [p] has to be left out, or false.
Object noPlace(Place p) {
  final dir = convertedSlice(p.slice, season: p.season);
  return Directory(dir).existsSync() ? false : 'no slice at $dir';
}

/// A session of the slice of [p], for a snapshot.
GameSession emptyIn(Place p) =>
    GameSession(
        convertedSlice(p.slice, season: p.season),
        timeSeed: fixedTimeSeed,
        log: (m) {
          if (m.contains('ScriptError')) errors.add(m);
        },
      )
      ..setDevice(1920, 1080)
      ..controls.focused = true;

/// A session in [p] that goes to the dialog [node].
GameSession sessionIn(Place p, String node, {int at = 8}) {
  mods(on: true);
  final g = emptyIn(p);
  startIn(g, p, node, at: at);
  return g;
}

/// Sends [g], a session in [p], to the dialog [node] after [at] seconds.
void startIn(GameSession g, Place p, String node, {int at = 8}) {
  g
    ..bootDebugEntry(g.bootEpisodeSet, p.script, null)
    ..drive = DriveScript([
      DriveStep(
        'GetTotalTime() > $at',
        'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
            "Game_SetSceneDialog('${p.dialog}') "
            "Dialog_Run('${p.dialog}', '$node', false)",
      ),
    ]);
}
