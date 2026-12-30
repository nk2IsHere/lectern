// The horde before the fortress of Ep105 for the tests.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

final String hordeSlice = convertedSlice('ep105_male', season: 's1');

/// Why a test has to be left out, or false.
Object get noHorde =>
    Directory(hordeSlice).existsSync() ? false : 'no slice at $hordeSlice';

/// The part of the UI mod runs the Lua of the player's mods.
void registerHorde() {
  // The tests of the friends turn them on.
  FriendsValues.tried = false;
  registerUiMod();
  registerCombatMod();
}

/// Turns the mod on or off for the sessions that start.
void mods({required bool on, String difficulty = 'Normal'}) {
  final dir = Directory.systemTemp.createTempSync('combat');
  addTearDown(() {
    PlayerMods.root = null;
    dir.deleteSync(recursive: true);
  });
  File('${dir.path}/${PlayerMods.stateFile}').writeAsStringSync(
    jsonEncode({
      'mods': [
        {
          'id': combatMod,
          'on': on,
          'options': {'difficulty': difficulty},
        },
      ],
    }),
  );
  PlayerMods.root = dir.path;
}

/// The errors of the scripts since the start of the test.
final errors = <String>[];

GameSession night() =>
    GameSession(
        hordeSlice,
        timeSeed: fixedTimeSeed,
        log: (m) {
          if (m.contains('ScriptError') || m.contains('Free Combat')) {
            errors.add(m);
          }
        },
      )
      ..setDevice(1920, 1080)
      ..controls.focused = true;

/// Starts the scene, or the fight in it at once.
void boot(GameSession g, {bool atFight = true}) {
  g.bootDebugEntry(g.bootEpisodeSet, 'JungleFortressNight', null);
  if (!atFight) return;
  const file = 'env_jungleFortressNight.dlog';
  g.drive = DriveScript([
    DriveStep(
      'GetTotalTime() > 4',
      'local id = Dialog_GetCurrentID() if id then DlgStop(id) end '
          "Game_SetSceneDialog('$file') "
          "Dialog_Run('$file', 'cs_fightSetup', false)",
    ),
  ]);
}

Fight? fightOf(GameSession g) =>
    (g.extensions.stateOf(combatMod) as CombatState?)?.fight;

bool plays(GameSession g, String chore) => g.runtime.engine.playing.any(
  (i) => (g.choreOf[i.controller] ?? '').toLowerCase().contains(chore),
);

/// A session in the horde as its fight begins, without a hand. The enemies stay
/// far away.
GameSession inHorde() {
  mods(on: true);
  final g = night();
  boot(g);
  while (fightOf(g) == null && g.clock < 30) {
    g.tick(1 / 60);
  }
  if (fightOf(g) == null) fail('no fight: ${errors.join('\n')}');
  return g;
}

/// A click of the left button.
void click(GameSession g) => g
  ..post(InputEvent(0x1080, 0, x: 0.5, y: 0.5))
  ..post(InputEvent(0x1080, 1, x: 0.5, y: 0.5));
