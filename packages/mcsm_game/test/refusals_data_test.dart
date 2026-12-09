@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Every S2 draw takes an effect of the app or a library form of the
/// episode's cook, and a draw that none takes is not drawn at all. The
/// scenes' whole listings, hidden agents and the UI scenes included, refuse
/// no draw (sceneRefusals). A cooked cache without its bundles has no
/// library index and refuses every library draw, such as the dialog timer's
/// bar and the struggle QTE's prompt.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final skip = overlayGameFile(slice, 'manifest.json') == null
      ? 'no S2 slice at $slice'
      : false;
  final episode =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skipEpisode = !SliceOverlays.playable(episode)
      ? 'no Ep201 slice at $episode'
      : false;

  String listed(SceneRefusals r) => [
    for (final MapEntry(:key, :value) in r.classes.entries)
      '$key: ${value.$1} draws, first ${value.$2}',
  ].join('\n');

  test('no draw of the treasure room\'s scenes is refused', () {
    final r = sceneRefusals(slice);
    expect(r.scenes['ui_dialog.scene'], greaterThan(0));
    expect(r.scenes['ui_quicktimeEvent.scene'], greaterThan(0));
    expect(r.classes, isEmpty, reason: listed(r));
  }, skip: skip);

  test('no draw of Ep201\'s Beacontown and UI scenes is refused', () {
    final r = sceneRefusals(
      episode,
      only: (s) => s == 'adv_beaconTown.scene' || s.startsWith('ui_'),
    );
    expect(r.scenes['adv_beaconTown.scene'], greaterThan(0));
    expect(r.classes, isEmpty, reason: listed(r));
  }, skip: skipEpisode);
}
