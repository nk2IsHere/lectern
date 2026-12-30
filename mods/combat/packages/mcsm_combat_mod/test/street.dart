// The fights in the street of Ep202 for the tests.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

final String streetSlice = convertedSlice('ep202_male', season: 's2');

/// Why a test has to be left out, or false.
Object get noStreet =>
    Directory(streetSlice).existsSync() ? false : 'no slice at $streetSlice';

/// The part of the UI mod runs the Lua of the player's mods.
void registerStreet() {
  // The tests of the friends turn them on.
  FriendsValues.tried = false;
  registerUiMod();
  registerCombatMod();
}

/// The errors of the scripts since the start of the test.
final errors = <String>[];

/// Turns the mod on or off for the sessions that start.
void mods({required bool on}) {
  final dir = Directory.systemTemp.createTempSync('combat');
  addTearDown(() {
    PlayerMods.root = null;
    dir.deleteSync(recursive: true);
  });
  File('${dir.path}/${PlayerMods.stateFile}').writeAsStringSync(
    jsonEncode({
      'mods': [
        {'id': combatMod, 'on': on},
      ],
    }),
  );
  PlayerMods.root = dir.path;
}

GameSession street() =>
    GameSession(
        streetSlice,
        timeSeed: fixedTimeSeed,
        log: (m) {
          if (m.contains('ScriptError')) errors.add(m);
        },
      )
      ..setDevice(1920, 1080)
      ..controls.focused = true;

void boot(GameSession g) {
  g
    ..bootDebugEntry(g.bootEpisodeSet, 'BeaconTownRebuilt', null)
    ..drive = DriveScript([
      DriveStep(
        'GetTotalTime() > 8',
        'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
            "Game_SetSceneDialog('env_beaconTownRebuilt.dlog') "
            "Dialog_Run('env_beaconTownRebuilt.dlog', 'cs_fightZombies', "
            'false)',
      ),
    ]);
}

Fight? fightOf(GameSession g) =>
    (g.extensions.stateOf(combatMod) as CombatState?)?.fight;

/// One frame of the hand. The mouse turns to the nearest enemy, W goes there
/// and the button swings with the bar.
void play(GameSession g, {double dt = 1 / 60}) {
  final keys = g.controls.keysDown..clear();
  if (fightOf(g) case final f?) {
    Foe? near;
    for (final o in f.foes) {
      if (o.alive && (near == null || o.away < near.away)) near = o;
    }
    var turn = 0.0;
    if (near != null) {
      final way = math.atan2(near.x - f.follow.x, near.z - f.follow.z);
      turn = wrapAngle(way - f.follow.yaw) * 0.1 / math.pi;
      if (near.away > 2.4) keys.add(0x57);
      if (near.away < 2.8 && f.attack.sword.ready >= 1) {
        g
          ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
          ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
      }
    }
    g.controls.hostCursor = (x: 0.5 - turn.clamp(-0.03, 0.03), y: 0.5);
  }
  g.tick(dt);
}

/// A session in the street as its first fight begins, without a hand.
GameSession inFight() {
  mods(on: true);
  final g = street();
  boot(g);
  while (fightOf(g) == null && g.clock < 30) {
    g.tick(1 / 60);
  }
  if (fightOf(g) == null) fail('no fight: ${errors.join('\n')}');
  return g;
}

/// Lets [seconds] go by without a hand.
void waits(GameSession g, double seconds) {
  for (var i = 0; i < seconds * 60; i++) {
    g.tick(1 / 60);
  }
}

/// A click of the left button.
void click(GameSession g) => g
  ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
  ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
