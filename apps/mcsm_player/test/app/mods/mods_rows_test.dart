import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/look.dart' show Look, ModFolders, SceneFrame;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/mods_rows.dart';
import 'package:mcsm_player/src/app/mods/play_mods.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_programs.dart';
import 'package:mcsm_player/src/app/mods/programs/running_mods.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mods_fixture.dart';

final class _Main extends ModsView {
  final done = <String>[];
  Set<String> installed = {'s1', 's2'};

  @override
  String? get fixed => null;
  @override
  bool fits(PlayerMod m) => m.dependencies.any(installed.contains);
  @override
  ModErrors? errorsOf(PlayerMod m) => PlayerMods.errors()[m.id];
  @override
  void open(PlayerMod m) => done.add('open ${m.id}');
  @override
  void setOption(PlayerMod m, ModOption o, Object value) =>
      PlayerMods.setOption(m.id, o.id, value);
  @override
  void changed() {}

  ({int done, int all})? textures;
  String? failure;
  Map<String, String> left = const {};
  @override
  ({int done, int all})? texturesOf(PlayerMod m) => textures;
  @override
  String? textureFailure(PlayerMod m) => failure;
  @override
  Map<String, String> leftOut(PlayerMod m) => left;
}

final class _Look extends Look {
  @override
  void compose(SceneFrame frame) {}
}

/// The rows of the Mods page in the main menu and in play.
void main() {
  test('a save shows two of its mods and the number of the others', () {
    String line(List<String> t) => stripMarkup(playedWith(t));
    expect(line(['A']), 'Played with: A');
    expect(line(['A', 'B']), 'Played with: A, B');
    expect(line(['A <x>', 'B', 'C', 'D']), 'Played with: A <x>, B and 2 more');
  });

  late ModsFixture f;
  setUp(() => f = ModsFixture());
  tearDown(() => f.close());

  UiSettingsPage page(ModsView v, String id, [UiSettingsChanges? c]) => modPage(
    v,
    PlayerMods.all().firstWhere((m) => m.id == id),
    changes: c ?? UiSettingsChanges(),
    path: const ['Settings'],
    onBack: () {},
  );
  T row<T extends UiSetting>(UiSettingsTab t, String id) =>
      t.rows.firstWhere((r) => r.id == id) as T;

  test('a mod with a look and no settings says that it changes the look', () {
    f.three();
    final v = _Main();
    const text = 'Changes the look of the whole game while it is on.';
    String about() =>
        row<UiSettingCheck>(modsTab(v), modRowId('play_clock')).description;
    expect(about(), isNot(contains(text)));
    addTearDown(ModPrograms.running.clear);
    ModPrograms.running['play_clock'] = RunningMod.inside(
      'play_clock',
      const ModFolders(own: '', data: '', cache: ''),
      look: _Look.new,
    );
    expect(about(), contains(text));
    expect(
      row<UiSettingCheck>(modsTab(v), modRowId('longer_choices')).description,
      isNot(contains(text)),
    );
  });

  test('the list and the states', () {
    final v = _Main();
    expect(
      [for (final r in modsTab(v).rows) r.label],
      ['Add a Mod', 'Get Help', 'No mods yet'],
    );
    f
      ..three()
      ..mod('new_api', title: 'New', api: 99)
      ..mod('other', title: 'Other', deps: 's1');
    PlayerMods.setOn('other', true);
    v.installed = {'s2'};
    final t = modsTab(v);
    expect(
      [for (final r in t.rows.skip(3)) r.id],
      [
        for (final id in [
          'play_clock',
          'longer_choices',
          'red_sky',
          'new_api',
          'other',
        ])
          'mod:$id',
      ],
    );
    final states = {
      for (final m in PlayerMods.all()) m.id: modState(v, m).state,
    };
    expect(states, {
      'play_clock': 'On',
      'longer_choices': 'Off',
      'red_sky': 'Stopped',
      'new_api': 'Needs a newer Lectern',
      'other': 'Not for the installed seasons',
    });
    final stopped = row<UiSettingCheck>(t, 'mod:red_sky');
    expect(stopped.status, 'Stopped');
    expect(stopped.warning, contains('Sky.lua:12'));
    expect(stopped.description, contains('Season Two'));
    expect(row<UiSettingCheck>(t, 'mod:new_api').switchable, isFalse);
    row<UiSettingCheck>(t, 'mod:red_sky').onOpen!();
    expect(v.done, ['open red_sky']);
  });

  test('the textures of a mod', () {
    f.three();
    final v = _Main();
    UiSettingCheck at(String id) => row<UiSettingCheck>(modsTab(v), 'mod:$id');
    v.left = {'textures/a.png': 'The game has no texture of this name.'};
    expect(at('play_clock').status, '');
    expect(at('play_clock').warning, startsWith('One picture is left out.'));
    v.failure = 'The disk is full.';
    expect(at('play_clock').status, 'No textures');
    expect(at('play_clock').warning, contains('The disk is full.'));
    v.textures = (done: 0, all: 0);
    expect(at('play_clock').status, 'Preparing');
    v.textures = (done: 98, all: 392);
    expect(at('play_clock').status, 'Preparing 25%');
    expect(at('play_clock').warning, contains('98 of 392 done'));
    // An error comes first, and a mod that is off prepares nothing.
    expect(at('red_sky').status, 'Stopped');
    expect(at('longer_choices').status, '');
  });

  test('the options of a mod and their defaults', () {
    f.three();
    final v = _Main(), c = UiSettingsChanges();
    UiSettingsTab tab() => page(v, 'play_clock', c).tabs.single;
    PlayerMod mod() => PlayerMods.all().first;
    row<UiSettingCheck>(tab(), 'option:greet').onChanged(false);
    row<UiSettingChoice>(tab(), 'option:corner').onChanged(0);
    expect(row<UiSettingSlider>(tab(), 'option:size').text, '2');
    row<UiSettingSlider>(tab(), 'option:size').onChanged(0.75);
    expect(mod().options, {'greet': false, 'corner': 'Left', 'size': 2.5});
    expect(row<UiSettingSlider>(tab(), 'option:size').text, '2.5');
    expect(c.count, 3);
    row<UiSettingButton>(tab(), uiResetRowId).onPressed();
    expect(mod().options, {'greet': true, 'corner': 'Right', 'size': 2.0});
    expect(row<UiSettingButton>(tab(), uiResetRowId).enabled, isFalse);
  });

  test('the order at its ends and Copy Error', () {
    f.three();
    final v = _Main();
    UiSettingButton at(String id, String what) =>
        row<UiSettingButton>(page(v, id).tabs.single, what);
    expect(at('play_clock', 'moveUp').enabled, isFalse);
    expect(at('play_clock', 'moveDown').enabled, isTrue);
    expect(at('red_sky', 'moveDown').enabled, isFalse);
    expect(at('red_sky', 'copyError').enabled, isTrue);
    expect(at('play_clock', 'copyError').enabled, isFalse);
  });

  test('in play only the options change', () {
    f.three();
    final sent = <UiEvent>[];
    final v = PlayMods(post: sent.add, onOpen: (_) {});
    final t = modsTab(v);
    expect(row<UiSettingButton>(t, 'addMod').disabled, v.fixed);
    final sky = row<UiSettingCheck>(t, 'mod:red_sky');
    expect((sky.enabled, sky.switchable, sky.warning), (true, false, v.fixed));
    final p = page(v, 'play_clock').tabs.single;
    row<UiSettingChoice>(p, 'option:corner').onChanged(0);
    expect(
      [for (final e in sent) e.toJson()],
      [
        ['player_mods', 'play_clock', 'option:corner', 'Left'],
      ],
    );
    expect(PlayerMods.all().first.options['corner'], 'Left');
    for (final id in ['moveUp', 'moveDown', 'openFolder', 'removeMod']) {
      expect(row<UiSettingButton>(p, id).disabled, v.fixed);
    }
    final model = UiModel()
      ..open(modsScreen)
      ..set(modsScreen, 'red_sky', 'errors', 2.0)
      ..set(modsScreen, 'red_sky', 'text', 'red_sky/init.lua:1: x')
      ..set(modsScreen, 'red_sky', 'stopped', true);
    v.screen = model.screens[modsScreen];
    expect(
      row<UiSettingCheck>(modsTab(v), 'mod:red_sky').warning,
      contains('init.lua:1'),
    );
    // Copying an error changes no mod.
    final sky2 = page(v, 'red_sky').tabs.single;
    expect(row<UiSettingButton>(sky2, 'copyError').enabled, isTrue);
  });

  test('a mod that comes with Lectern has a switch and stays', () {
    final v = _Main();
    f.three();
    PlayerMods.shipped = true;
    PlayerMods.forget();
    final rows = modsTab(v).rows;
    final at = rows.indexWhere((r) => r.id == 'ourMods');
    expect(rows[at].label, 'Comes with Lectern');
    expect(
      [for (final r in rows.skip(at + 1)) r.label],
      [
        'Free Combat',
        'Dialog Log',
        'Story Mode Extras',
        'Original Game Fixes',
        'Flowchart',
      ],
    );
    final combat = rows[at + 1] as UiSettingCheck;
    expect((combat.value, combat.switchable), (false, true));
    final extras = rows[at + 3] as UiSettingCheck;
    expect((extras.value, extras.switchable), (false, true));
    final fixes = rows[at + 4] as UiSettingCheck;
    expect((fixes.value, fixes.switchable), (true, true));
    fixes.onChanged(false);
    final t = page(v, 'fixes').tabs.single;
    expect(row<UiSettingButton>(t, 'removeMod').disabled, contains('comes'));
    expect(row<UiSettingButton>(t, 'moveUp').disabled, isNotNull);
    expect(row<UiSettingButton>(t, 'openFolder').disabled, isNull);
    final yours = page(v, 'play_clock').tabs.single;
    expect(
      row<UiSettingButton>(yours, 'moveDown').description,
      endsWith('is number 1 of 3.'),
    );
  });
}
