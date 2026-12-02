@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The scenes a scene's dialogs load at a node's end, which the player
/// reads ahead once that scene is opened or added (GameSessionReadAhead):
/// Ep201's treasure room adds BeaconTown in its first second
/// (env_orderHallTreasureRoom_intro's cs_Enter2), and BeaconTown leads to
/// the caves' tunnels and the next-time scene.
void main() {
  final episode =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201', season: 's2');
  final skip = !File('$episode/manifest.json').existsSync()
      ? 'no Ep201 slice at $episode'
      : false;

  test('a scene names the scenes its dialogs load', () {
    final g = GameSession(episode, timeSeed: 5);
    List<String> from(String scene) =>
        scenesLoadedFrom(g.slice, g.dialogs, scene);
    expect(from('adv_orderHallTreasureRoom201.scene'), [
      'adv_beaconTown.scene',
    ]);
    expect(
      from('adv_beaconTown.scene'),
      unorderedEquals([
        'adv_caveWondersTunnels.scene',
        'adv_nextTimeOnMC201.scene',
      ]),
    );
    expect(from('ui_notification.scene'), isEmpty);
  }, skip: skip);

  // Ep202's recap ends in a script node that runs Game_EndScene(
  // "BeaconTownDamaged"): the scene that script opens is read ahead too.
  final ep202 =
      Platform.environment['MCSM_S2_EP202_SLICE'] ??
      convertedSlice('ep202', season: 's2');
  test(
    'a dialog script node names the next scene',
    () {
      final g = GameSession(ep202, timeSeed: 5);
      expect(scenesLoadedFrom(g.slice, g.dialogs, 'adv_previouslyOn.scene'), [
        'adv_beaconTownDamaged.scene',
      ]);
    },
    skip: (overlayGameFile(ep202, 'manifest.json') != null)
        ? false
        : 'no Ep202 slice',
  );

  // The pause menu's script (Menu_Pause.lua owns ui_menuPause.scene) names
  // Menu_Main.lua, which opens the menu's key art scene; the inventory,
  // open all episode, leads nowhere.
  test(
    'a menu scene names the scene its scripts open',
    () {
      final g = GameSession(ep202, timeSeed: 5);
      final names = readScriptNames(ep202);
      expect(scriptScenesOf(g.slice, names, 'ui_menuPause.scene'), [
        'adv_keyArt201.scene',
      ]);
      expect(scriptScenesOf(g.slice, names, 'ui_inventory.scene'), isEmpty);
      expect(
        scriptChoresOf(names, ['adv_keyArt201.scene']),
        contains('ui_keyArt.chore'),
      );
    },
    skip: (overlayGameFile(ep202, 'manifest.json') != null)
        ? false
        : 'no Ep202 slice',
  );

  // A new game of Ep202 shows the recap's scene, then the scene the
  // recap's first Cutscenes chain names (SceneLoader_Init).
  test(
    'an episode names the scenes its new game shows first',
    () {
      final g = GameSession(ep202, timeSeed: 5);
      final set = g.slice.episodeSet!;
      final first =
          g.runtime.props
                  .resource('$set.prop')!
                  .get(symbolOfLua('Episode - First Script'))!
                  .value
              as String;
      final ep = episodeOpening(g.slice, g.dialogs, first);
      expect(ep.opening, [
        'adv_previouslyOn.scene',
        'adv_previouslyOnBeaconTown201.scene',
      ]);
      expect(ep.locations, contains('adv_beacontowndamaged.scene'));
    },
    skip: (overlayGameFile(ep202, 'manifest.json') != null)
        ? false
        : 'no Ep202 slice',
  );
}
