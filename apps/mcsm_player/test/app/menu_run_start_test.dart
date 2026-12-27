import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show InputReplay;
import 'package:mcsm_player/src/app/menu/episode_pages.dart' show bySlot;
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/menu/playthrough.dart';
import 'package:mcsm_player/src/app/menu/save_delete.dart';

const MenuStart _run = (
  entry: CatalogEntry(
    name: 'ep101',
    path: '/game/ep101_male',
    season: 1,
    episodeSet: 'Minecraft101',
    scene: 'adv_theEnd.scene',
  ),
  start: {'kind': 'continue', 'slot': 'saveslot2.bundle'},
);

void main() {
  test("a game point started in a menu run ends at the menu, in the run's "
      'slot when it has none of its own', () {
    final start = {'kind': 'debug', 'script': 'EllieInterior'};
    expect(menuRunStart(start, _run), {
      'kind': 'debug',
      'script': 'EllieInterior',
      'slot': 'saveslot2.bundle',
      'mainMenu': true,
    });
    expect(
      menuRunStart({...start, 'slot': testRunSlot}, _run),
      containsPair('slot', testRunSlot),
    );
  });

  test('a save plays on in its own slot', () {
    expect(
      menuRunStart({
        'kind': 'continue',
        'save': '_saveslot12_autosave.bundle',
      }, _run),
      containsPair('slot', 'saveslot12.bundle'),
    );
  });

  test('a run the menu did not begin keeps its start', () {
    final start = {'kind': 'continue'};
    expect(menuRunStart(start, null), same(start));
  });

  test('a route replay keeps the start of its header', () {
    expect(menuRunStart(null, _run), isNull);
  });

  test('the next episode starts in the slot of the session that ended', () {
    String? slot(MenuStart? run) => run?.start['slot'] as String?;
    expect(
      slot(menuRunIn(_run, {'kind': 'debug', 'slot': testRunSlot})),
      testRunSlot,
    );
    final replay = InputReplay.parse(
      '{"mcsmRoute":1,"seed":1,"start":{"slot":"saveslot3.bundle"},"t0":0}\n',
    );
    expect(slot(menuRunIn(_run, null, replay)), 'saveslot3.bundle');
    expect(slot(menuRunIn(_run, {'kind': 'debug'})), 'saveslot2.bundle');
    expect(menuRunIn(null, {'slot': testRunSlot}), isNull);
  });

  test('the test run has a name and stands after the playthroughs', () {
    expect(playthroughName(testRunSlot), 'Test Run');
    expect(playthroughName('saveslot10.bundle'), 'Playthrough 10');
    expect(
      [testRunSlot, 'saveslot10.bundle', 'saveslot2.bundle']..sort(bySlot),
      ['saveslot2.bundle', 'saveslot10.bundle', testRunSlot],
    );
  });
}
