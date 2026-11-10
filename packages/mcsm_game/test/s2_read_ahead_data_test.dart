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
      mcsmPath('converted/s2/slices/ep201');
  final skip = !File('$episode/manifest.json').existsSync()
      ? 'no Ep201 slice at $episode'
      : false;

  test('a scene names the scenes its dialogs load', () {
    final g = GameSession(episode, timeSeed: 5);
    List<String> from(String scene) =>
        s2ScenesLoadedFrom(g.slice, g.dialogs, scene);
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
}
