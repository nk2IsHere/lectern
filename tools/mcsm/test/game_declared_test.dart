import 'dart:io';

// The base declarations' slices with the arguments of `mcsm slice`, which
// must stay those that the tool made the game folder's overlays with.

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_update.dart' show GameSlice;
import 'package:test/test.dart';

const _treehouse = [
  'logic', 'ui_overlay', 'ui_dialog', 'ui_inventory', 'ui_subtitle', //
  'ui_reticle', 'ui_menuPause', 'ui_bgMusic_menuPause', 'ui_header',
  'ui_headerBig', 'ui_listButton', 'ui_listButtonBig', 'ui_listSlider',
  'ui_listSliderBig', 'ui_listToggle', 'ui_listToggleBig', 'ui_popup',
  'ui_popupBig', 'ui_popupButton', 'ui_popupButtonBig', 'ui_tooltipDisplay',
  'ui_notification', 'ui_struggle', 'ui_action',
];

const _treasureRoom = [
  'logic', 'ui_overlay', 'ui_dialog', 'ui_inventory', 'ui_subtitle', //
  'ui_reticle', 'ui_fryingPan', 'audio', 'ui_quicktimeEvent',
  'ui_notification',
];

String _scenes(List<String> names) =>
    '--add-scenes=${[for (final n in names) '$n.scene'].join(',')}';

/// The tool's slice list before the declarations.
final _before = <GameSlice>[
  for (var e = 1; e <= 8; e++)
    (
      season: 's1',
      name: 'ep10$e',
      args: ['--episode=Minecraft10$e', '--views'],
    ),
  (
    season: 's1',
    name: 'adv_forestTreehouse',
    args: [
      'adv_forestTreehouse.scene',
      '--episode=Minecraft101',
      _scenes(_treehouse),
      '--views',
    ],
  ),
  for (var e = 1; e <= 5; e++)
    (
      season: 's2',
      name: 'ep20$e',
      args: ['--episode=Minecraft20$e', '--views'],
    ),
  (
    season: 's2',
    name: 'adv_orderHallTreasureRoom201',
    args: [
      'adv_orderHallTreasureRoom201.scene',
      _scenes(_treasureRoom),
      '--views',
    ],
  ),
];

void main() {
  final d = Declarations.read(root: mcsmRepo()!);
  List<String> lines(List<GameSlice> slices) => [
    for (final s in slices) '${s.season} ${s.name} ${s.args.join(' ')}',
  ];

  test('the slices and their arguments are those of the list before, an '
      "episode's as its male Jesse's layer", () {
    expect(lines(GameSlices(d).slices), [
      for (final s in _before)
        s.args.first.startsWith('--episode=')
            ? '${s.season} ${s.name}_male ${s.args.join(' ')}'
            : '${s.season} ${s.name} ${s.args.join(' ')}',
    ]);
  });

  test("each episode's female Jesse is its slice with --option=female", () {
    expect(lines(GameSlices(d).options), [
      for (final s in _before)
        if (s.args.first.startsWith('--episode='))
          '${s.season} ${s.name}_female ${[...s.args, '--option=female'].join(' ')}',
    ]);
  });

  test('a release makes the play slices, a checkout every one', () {
    final play = GameSlices(d, scopes: defaultScopes(release: true));
    expect(
      play.slices.map((s) => s.name),
      isNot(contains('adv_forestTreehouse')),
    );
    expect(play.slices, hasLength(13));
    expect(GameSlices(d).slices, hasLength(15));
    expect(scopesOf('check', release: true), {SliceScope.check});
    expect(scopesOf(null, release: false), SliceScope.values.toSet());
  });

  test('a named slice that a run cannot make is refused with its reason', () {
    final tmp = Directory.systemTemp.createTempSync('game_declared');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final play = GameSlices(d, scopes: defaultScopes(release: true));
    expect(
      play.refused(['ep101', 'ep101_male', 'ep203_female'], tmp.path),
      isEmpty,
    );
    final why = play.refused(['ep101', 'adv_forestTreehouse', 'ep9'], tmp.path);
    expect(why, hasLength(2));
    expect(why.first, contains('of the scope check'));
    expect(why.first, contains('Nothing was converted'));
    expect(why.last, startsWith('no slice has the name ep9'));
    expect(GameSlices(d).refused(['adv_forestTreehouse'], tmp.path), isEmpty);
    expect(play.refused(['ep201'], tmp.path, 's2'), isEmpty);
    expect(
      play.refused(['ep201'], tmp.path, 's1').single,
      startsWith('ep201 is a slice of s2'),
    );
    // A folder of it can still be migrated.
    Directory('${tmp.path}/adv_forestTreehouse').createSync();
    expect(play.refused(['adv_forestTreehouse'], tmp.path), isEmpty);
  });

  test('an overlay of any scope leads to its slice', () {
    final play = GameSlices(d, scopes: {SliceScope.play});
    expect(play.ofOverlay('adv_orderHallTreasureRoom201')?.season, 's2');
    expect(play.ofOverlay('ep203_female')?.args.last, '--option=female');
    expect(play.optionOf('ep203_female'), 'ep203_male');
    expect(play.optionOf('ep203_male'), isNull);
    expect(play.reusedBy('ep203_female'), 'ep203_male');
    expect(play.ofOverlay('ep209'), isNull);
    expect(play.baseOf('s2'), 'ep201_male');
  });
}
