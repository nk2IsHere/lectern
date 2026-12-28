import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/choice_record.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/game_menu.dart' show MenuStart;
import 'package:mcsm_player/src/app/menu/menu_service.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/scripts/script_library.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';
import 'package:mcsm_player/src/app/platform/input_names.dart';
import 'package:mcsm_player/src/app/platform/mod_actions.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show modsScreen, ranItem;
import 'package:prismarine_ui/prismarine_ui.dart' show UiEvent;

import 'fake_session.dart';

/// The episodes, playthroughs and choices that the player scripts get, and
/// the starts that they ask for.
void main() {
  late Directory tmp;
  late String root;
  late List<String> lines;
  late PlayerScripts scripts;
  late List<MenuStart> started;

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void mod(String player, {String parts = 'saves, input, menus'}) {
    write(
      'mods/one/metadata.yml',
      'title: One\nversion: "1.0"\napi: 1\ndependencies: [s9]\n'
          'player: [$parts]\n',
    );
    write('mods/one/player.lua', 'local Player = ...\n$player');
    PlayerMods.setOn('one', true);
  }

  List<String> logged() => [
    for (final l in lines)
      if (l.startsWith('mod one: ') && !l.endsWith('player.lua starts'))
        l.substring('mod one: '.length),
  ];

  /// An episode of season 2 whose folder has both Jesses.
  LibraryEpisode episode(int n, {bool female = true}) => (
    entry: CatalogEntry(
      name: 'ep20${n}_male',
      path: '$root/game/ep20${n}_male',
      season: 2,
      episodeSet: 'Minecraft20$n',
      scene: '',
      overlays: {if (female) 'female': '$root/game/ep20${n}_female'},
    ),
    title: 'Title $n',
  );

  MenuSave save(
    String bundle, {
    String slot = 'saveslot1.bundle',
    int n = 1,
    int? serial,
  }) => MenuSave(
    bundle: bundle,
    slot: slot,
    episode: n,
    date: '2026-12-0$n',
    project: 'Minecraft20$n',
    serial: serial ?? n,
    mods: const ['Play Time'],
  );

  /// Gives the lists as the main menu does. `saveslot1` is a male Jesse who
  /// finished episode 1, `saveslot10` a female one without an end.
  void take() => scripts.library.take(
    [episode(1), episode(2), episode(3, female: false)],
    {
      2: (
        data: MenuSeasonData(
          texts: const {},
          prefs: const {},
          saves: [
            save('_saveslot1_autosave.bundle', n: 2),
            save('_saveslot1_checkpoint1.bundle', serial: 12),
            save('_saveslot10_autosave.bundle', slot: 'saveslot10.bundle'),
          ],
          choices: const [
            MenuChoice(
              slot: 'saveslot1.bundle',
              episode: 1,
              choice: 'Did you\nhelp?',
              option: 'Yes',
              percent: 61,
              image: 'x',
            ),
          ],
          finished: const {
            'saveslot1.bundle': {1},
          },
          jesse: const {'saveslot1.bundle': 7, 'saveslot10.bundle': 1},
        ),
        marks: const [
          MenuMark(
            slot: 'saveslot1.bundle',
            episode: 1,
            option: 'Hello',
            note: 'Petra will remember that',
          ),
        ],
        store: '$root/store',
      ),
    },
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('script_library');
    root = slashed(tmp.path);
    write('game/s9/metadata.yml', 'order: 1\n');
    write('game/ep901/metadata.yml', 'dependencies: [s9]\n');
    for (final b in [
      '_saveslot1_autosave',
      '_saveslot1_checkpoint1',
      '_saveslot10_autosave',
    ]) {
      write('store/bundles/$b.bundle.json', '{}');
      File(
        '$root/store/bundles/$b.bundle.json',
      ).setLastModifiedSync(DateTime(2026));
    }
    PlayerMods.shipped = false;
    PlayerMods.root = '$root/mods';
    lines = [];
    started = [];
    scripts = PlayerScripts(log: lines.add);
    scripts.library.onStart = started.add;
  });

  tearDown(() {
    scripts.flush();
    SessionModErrors.dropPlayer();
    ModActions.drop();
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  /// The start for [s] or the reason that there is none.
  Object start(ScriptStart s) {
    try {
      final m = scripts.library.startOf(s);
      return {'path': baseNameOf(m.entry.path), ...m.start};
    } on StartRefused catch (e) {
      return e.reason;
    }
  }

  test('the lists are there once the main menu has read them', () {
    mod('''
local function show()
  local e = Player.Episodes()
  if not e then return Player.Log("none") end
  Player.Log(#e .. " " .. e[2].id .. " " .. e[2].title .. " " .. e[2].number)
  local p = Player.Playthroughs(2)
  for _, x in ipairs(p) do
    Player.Log(x.id .. " " .. x.jesse .. " " .. #x.finished .. " " .. #x.saves)
  end
  Player.Log(p[1].finished[1] .. " " .. p[1].saves[2].episode .. " " ..
      p[1].saves[2].mods[1])
  for _, c in ipairs(Player.Choices("saveslot1.bundle", "ep201")) do
    Player.Log((c.choice or "-") .. " " .. c.option .. " " ..
        (c.percent or c.note))
  end
  Player.Log(#Player.Choices("saveslot10.bundle", "ep201") .. " " ..
      tostring(Player.Playthroughs(1)) .. " " ..
      tostring(Player.Branches("ep201")))
end
show()
Player.On("library", show)
''');
    scripts.menuShown();
    expect(logged(), ['none']);
    lines.clear();
    take();
    expect(logged(), [
      '3 ep202 Title 2 2',
      'saveslot1.bundle male 1 2',
      'saveslot10.bundle female 0 1',
      'ep201 ep202 Play Time',
      'Did you help? Yes 61',
      '- Hello Petra will remember that',
      '0 nil nil',
    ]);
  });

  test('the branch table is the one that the cook made', () {
    write('game/ep201_male/cooked/branches.json', '{"format":1,"keys":{}}');
    mod('''
Player.On("library", function()
  Player.Log(Player.Branches("ep201").format)
  Player.Branches("ep299")
end)
''');
    scripts.menuShown();
    take();
    expect(logged().first, '1');
    expect(lines.last, contains("there is no episode 'ep299'"));
  });

  test(
    'the story of an episode with the option that a playthrough took',
    () async {
      String sym(int crc) => hex64(crc);
      final silent = 'a' * 16, first = 'b' * 16, choice = 'c' * 16;
      write(
        'game/ep201_male/cooked/branches.json',
        jsonEncode({
          'format': 1,
          'keys': {
            'Met': {
              'readBy': ['env_later#dddddddddddddddd'],
              'setBy': <String>[],
            },
          },
          'choices': [
            {
              'dialog': 'env_one',
              'node': choice,
              'options': [
                {
                  'index': 0,
                  'lineId': 7,
                  'sets': [
                    {'key': 'Met'},
                  ],
                },
                {'index': 1, 'lineId': null, 'sets': <Object>[]},
              ],
            },
          ],
        }),
      );
      Map<String, Object?> option(String id, String to) => {
        'kind': 'choice',
        'id': id,
        'link': {'to': to},
      };
      write(
        'game/ep201_male/flows/env_one.flow.json',
        jsonEncode({
          'nodes': [
            {
              'id': choice,
              'kind': 'choices',
              'choices': [option('1' * 16, first), option('2' * 16, silent)],
            },
            {'id': first, 'kind': 'logic'},
            {'id': silent, 'kind': 'idle'},
          ],
        }),
      );
      write(
        'store/estores/_saveslot1_id.estore.json',
        jsonEncode({
          'name': '_saveslot1_id.estore',
          'events': [
            {
              'id': 1,
              'data': [
                {
                  'key': {'sym': sym(symbolOfLua('Save Serial'))},
                  'values': [
                    {'num': 12},
                  ],
                },
              ],
            },
            {
              'id': 2,
              'data': [
                {
                  'key': {'sym': sym(symbolOfLua('Executing Dialog Node'))},
                  'values': [
                    {'sym': first},
                  ],
                },
              ],
            },
          ],
        }),
      );
      write(
        'store/bundles/_saveslot1_checkpoint1.bundle.json',
        jsonEncode({
          'entries': {
            'metadata_save.prop': {
              'props': [
                {
                  'key': {r'$sym': sym(symbolOfLua('Saved Game Serial'))},
                  'value': 12,
                },
              ],
            },
          },
        }),
      );
      write('store/previews/_saveslot1_checkpoint1.bundle.png', 'png');
      mod('''
Player.On("library", function()
  local s = Player.Story("ep201", "saveslot1.bundle")
  if not s then return Player.Log("reading") end
  Player.Log(#s .. " " .. s[1].id .. " " .. s[1].taken .. " " ..
      s[1].options[1].readers[1] .. " " ..
      tostring(Player.Ran("saveslot1.bundle", "ep201", "env_one#$first")) ..
      tostring(Player.Ran("saveslot1.bundle", "ep201", "$silent")))
  local other = Player.Story("ep201", "saveslot10.bundle")
  Player.Log(tostring(other[1].taken) .. " " .. tostring(other[1].save))
  Player.Log(s[1].save .. " " .. s[1].picture)
  Player.Ran("saveslot1.bundle", "ep201", "none")
end)
''');
      // The program's library holds timers, which no worker isolate can take.
      final timer = Timer(const Duration(minutes: 1), () {});
      addTearDown(timer.cancel);
      scripts.library.onStart = (s) {
        if (timer.isActive) started.add(s);
      };
      scripts.menuShown();
      take();
      for (var i = 0; i < 200 && logged().length < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(logged().take(5), [
        'reading',
        'reading',
        '1 env_one#$choice 1 env_later truefalse',
        'nil nil',
        '12 save/2/saveslot1/12',
      ]);
      expect(
        scripts.library.previewOf('save/2/saveslot1/12')?.path,
        '$root/store/previews/_saveslot1_checkpoint1.bundle.png',
      );
      expect(scripts.library.previewOf('save/2/saveslot1/13'), isNull);
      expect(scripts.library.previewOf('../secret'), isNull);

      // A copy of the playthrough starts from that save.
      ScriptStart copy(int n, {String? playthrough = 'saveslot1.bundle'}) =>
          ScriptStart(episode: 'ep201', playthrough: playthrough, copy: n);
      expect(start(copy(12)), {
        'path': 'ep201_male',
        'kind': 'continue',
        'slot': 'saveslot11.bundle',
        'copy': {
          'store': '$root/store',
          'from': 'saveslot1.bundle',
          'save': 12,
        },
      });
      expect(
        start(copy(3)),
        "the playthrough 'saveslot1.bundle' has no save 3",
      );
      expect(
        start(copy(12, playthrough: null)),
        "'copy' needs 'playthrough' alone",
      );
      expect(lines.last, contains("'none' is not the id of a node"));

      // The running game tells what its log has not saved yet.
      lines.clear();
      final s = FakeSession(
        '$root/game/ep901',
        episode: 'ep201',
        playthrough: 'saveslot1.bundle',
      );
      scripts.opened(s);
      scripts.library.run(scripts.library.episode('ep201')!, s.playthrough!);
      final ask = s.posted.single;
      expect(
        (ask.screen, ask.item, ask.action, ask.value),
        (modsScreen, ranItem, 'ask', 'saveslot1'),
      );
      s.game(
        (m) => m
          ..set(modsScreen, ranItem, 'n', 1.0)
          ..set(modsScreen, ranItem, 'nodes', silent),
      );
      scripts.frame(0);
      expect(logged().first, '1 env_one#$choice 2 env_later falsetrue');
      // A pause asks again and shows the last answer meanwhile.
      s.paused = true;
      scripts.frame(0);
      expect(
        scripts.library
            .run(scripts.library.episode('ep201')!, s.playthrough!)!
            .run
            .taken,
        {'env_one#$choice': 1},
      );
      expect(s.posted, hasLength(2));
    },
  );

  test('the starts of the main menu', () {
    take();
    expect(
      start(
        const ScriptStart(episode: 'ep201', playthrough: 'saveslot1.bundle'),
      ),
      {'path': 'ep201_male', 'kind': 'episode', 'slot': 'saveslot1.bundle'},
    );
    // The playthrough's Jesse decides on the overlay.
    expect(
      start(
        const ScriptStart(episode: 'ep202', playthrough: 'saveslot10.bundle'),
      ),
      {
        'path': 'ep202_female',
        'kind': 'episode',
        'slot': 'saveslot10.bundle',
        'choices': 'save',
      },
    );
    expect(
      start(
        const ScriptStart(
          episode: 'ep202',
          fresh: true,
          jesse: 'female',
          choices: 'b',
        ),
      ),
      {
        'path': 'ep202_female',
        'kind': 'episode',
        'slot': 'saveslot11.bundle',
        'jesse': 1,
        'choices': 'B',
      },
    );
    expect(
      start(
        const ScriptStart(episode: 'ep202', save: '_saveslot1_autosave.bundle'),
      ),
      {
        'path': 'ep202_male',
        'kind': 'continue',
        'save': '_saveslot1_autosave.bundle',
        'slot': 'saveslot1.bundle',
      },
    );
  });

  test('a start that the main menu would not offer has a reason', () {
    expect(
      start(const ScriptStart(episode: 'ep201', fresh: true)),
      "there is no episode 'ep201'",
    );
    take();
    expect(
      {
        for (final s in const [
          ScriptStart(episode: 'ep201'),
          ScriptStart(
            episode: 'ep201',
            playthrough: 'saveslot1.bundle',
            fresh: true,
          ),
          ScriptStart(episode: 'ep201', playthrough: 'saveslot2.bundle'),
          ScriptStart(
            episode: 'ep201',
            playthrough: 'saveslot1.bundle',
            jesse: 'male',
          ),
          ScriptStart(episode: 'ep201', fresh: true, jesse: 'nobody'),
          ScriptStart(episode: 'ep202', fresh: true, choices: 'own'),
          ScriptStart(episode: 'ep202', fresh: true, choices: 'c'),
          ScriptStart(episode: 'ep203', playthrough: 'saveslot10.bundle'),
          ScriptStart(episode: 'ep201', save: '_saveslot9_autosave.bundle'),
          ScriptStart(episode: 'ep201', save: '_saveslot1_autosave.bundle'),
          ScriptStart(
            episode: 'ep202',
            save: '_saveslot1_autosave.bundle',
            point: 1,
          ),
          ScriptStart(
            episode: 'ep201',
            fresh: true,
            import: 'saveslot1.bundle',
          ),
        ])
          start(s),
      },
      {
        "it needs either 'playthrough' or 'new'",
        "there is no playthrough 'saveslot2.bundle'",
        'a playthrough keeps its Jesse',
        "there is no Jesse 'nobody'",
        'a new playthrough has no choices of its own',
        "'c' is not one of own, random, a, b",
        "the episode is not converted for the Jesse 'female'",
        "there is no save '_saveslot9_autosave.bundle'",
        "the save '_saveslot1_autosave.bundle' is of another episode",
        "'save', 'point', 'copy' and 'choices' do not go together",
        "there is no playthrough 'saveslot1.bundle' to import",
      },
    );
  });

  test('a save that the game wrote again since is no start', () {
    take();
    final f = File('$root/store/bundles/_saveslot1_checkpoint1.bundle.json')
      ..setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    const s = ScriptStart(
      episode: 'ep201',
      save: '_saveslot1_checkpoint1.bundle',
    );
    expect(
      start(s),
      "the save '_saveslot1_checkpoint1.bundle' changed during play",
    );
    f.deleteSync();
    expect(start(s), contains('changed during play'));
  });

  const go = '''
local function go()
  Player.Log(tostring(Player.Start{episode = "ep201", new = true}))
end
''';

  test('only a press of the player starts an episode', () async {
    mod('''
$go
Player.On("library", go)
Player.OnInput("page", function(item, action)
  if action ~= "close" then go() end
end)
''');
    write(
      'mods/one/screens/page.rfwtxt',
      'import core;\n'
          'widget root = SizedBox();\n',
    );
    scripts.menuShown();
    take();
    expect(lines.last, contains('only in a function that a press of the'));
    lines.clear();
    scripts.screens.post(const UiEvent('one.page', 'x', 'press'));
    expect(logged(), ['true']);
    // The start comes after the function returned.
    expect(started, isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(started.single.start, {
      'kind': 'episode',
      'slot': 'saveslot11.bundle',
      'jesse': 7,
    });
  });

  test('in play the player is asked first', () async {
    mod('''
$go
Player.On("key", function(key, down) if key == "h" then go() end end)
''');
    scripts.menuShown();
    take();
    final s = FakeSession('$root/game/ep901');
    scripts
      ..opened(s)
      ..input(inputNamed('h')!, true);
    expect(logged(), ['true']);
    await Future<void>.delayed(Duration.zero);
    expect(started, isEmpty);
    s.controls.leave!();
    expect(started, hasLength(1));
    // Letting the key go is no press.
    lines.clear();
    scripts.input(inputNamed('h')!, false);
    expect(lines.single, contains('only in a function'));
    expect(started, hasLength(1));
  });

  test('a call without the part and wrong fields are errors', () {
    mod('Player.On("library", function() end)', parts: 'input');
    scripts.menuShown();
    expect(lines.last, contains('player: [input, saves]'));
    mod('''
Player.On("key", function(key, down)
  local t = {a = {new = true}, b = {episode = 1}, c = {episode = "ep201", x = 1}}
  Player.Start(t[key])
end)
''');
    PlayerMods.forget();
    scripts.sync(force: true);
    take();
    scripts.opened(FakeSession('$root/game/ep901'));
    String reason(String key) {
      scripts.input(inputNamed(key)!, true);
      return lines.last;
    }

    expect(reason('a'), contains("'episode' is missing"));
    expect(reason('b'), contains("'episode' has a wrong value"));
    expect(reason('c'), contains("there is no field 'x'"));
  });
}
