@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_snap/prismarine_snap.dart' show SnapError;
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:test/test.dart';

import 'plain_game.dart';

/// Mods that a player added, in the treasure room with the repository's UI
/// mod. Each test writes its mods into a folder of its own.
void main() {
  registerUiMod();
  final game = gameDir();
  const episode = 'adv_orderHallTreasureRoom201';
  final repo = mcsmRepo();
  final skip = !Directory('$game/$episode').existsSync()
      ? 'no treasure room in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  late Directory folder, root;
  setUp(() {
    folder = plainGame(game, addTearDown);
    File('${folder.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    root = Directory.systemTemp.createTempSync('player_mods');
    PlayerMods.shipped = false;
    PlayerMods.root = root.path;
  });
  tearDown(() {
    PlayerMods.root = null;
    root.deleteSync(recursive: true);
  });

  void mod(String id, Map<String, String> files) {
    for (final MapEntry(key: name, value: text) in {
      'metadata.yml':
          'title: $id\nversion: "1.0"\napi: 1\ndependencies: [s2]\n',
      ...files,
    }.entries) {
      File('${root.path}/$id/$name')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    PlayerMods.add(id, on: true);
  }

  final replay = InputReplay.parse(
    skip != false
        ? '{"mcsmRoute": 1, "seed": 1}\n'
        : utf8.decode(
            gzip.decode(
              File(
                '$repo/packages/mcsm_game/test/fixtures/treasure_room/'
                'branch-1_route.jsonl.gz',
              ).readAsBytesSync(),
            ),
          ),
  );
  late List<String> lines;
  GameSession start() {
    lines = [];
    late final GameSession g;
    g = GameSession(
      '${folder.path}/$episode',
      dt: 1 / 60,
      time: () => replay.seed + g.clock.floor(),
      log: lines.add,
    );
    bootStart(g, replay.start!);
    return g;
  }

  void ticks(GameSession g, int n) {
    for (var i = 0; i < n; i++) {
      g.tick(1 / 60);
      g.prismUi!.update(g);
    }
  }

  Object? shown(GameSession g, String id, String key) =>
      g.prismUi!.model.get('player_mods', id, key);
  Object? global(GameSession g, String name) => g.lua.vm.globals.get(name);
  // The game's start makes a second Lua state on the first tick, so a mod
  // counts one tick less than the session.
  Iterable<String> errors() => lines.where((l) => l.startsWith('ScriptError'));

  test('a mod runs at the boot and after a script, with its own globals', () {
    mod('one', {
      'init.lua': '''
local PrismUI, Mod = ...
_G.oneBoot = Mod.Id .. Mod.Version .. Mod.Api .. type(LogicGet)
PrismUI.Open("main")
PrismUI.Set("main", "title", "text", "Hello")
''',
      'scripts/Subtitle.lua': '''
mine = 'one'
_G.oneSees = mine
''',
    });
    mod('two', {
      'init.lua': 'local PrismUI = ... PrismUI.Open("main")',
      'scripts/subtitle.lua': '_G.twoSees = tostring(mine)',
    });
    final g = start();
    ticks(g, 60);
    expect(errors(), isEmpty);
    expect(global(g, 'oneBoot'), 'one1.01function');
    expect(global(g, 'oneSees'), 'one');
    expect(global(g, 'twoSees'), 'nil');
    expect(global(g, 'mine'), isNull);
    final m = g.prismUi!.model;
    expect(m.get('one.main', 'title', 'text'), 'Hello');
    expect(m.isOpen('two.main'), isTrue);
    // The UI mod's own file of the script ran too.
    expect(m.isOpen('subtitle'), isTrue);
    expect(shown(g, 'one', 'errors'), isNull);
  }, skip: skip);

  test('a mod has no files or programs of the computer', () {
    mod('one', {
      'data/a.txt': 'text',
      'init.lua': '''
local _, Mod = ...
_G.files = tostring(io and io.open and io.open("/etc/hosts"))
_G.programs = tostring(os.execute and os.execute("ls"))
_G.own = Mod.Read("data/a.txt") .. tostring(Mod.Read("data/b.txt"))
_G.outside = select(2, pcall(Mod.Read, "../mods.json"))
''',
    });
    final g = start();
    expect(errors(), isEmpty);
    expect(global(g, 'files'), 'nil');
    expect(global(g, 'programs'), isNot('true'));
    expect(global(g, 'own'), 'textnil');
    expect(global(g, 'outside'), contains("no path in the mod's folder"));
  }, skip: skip);

  test('an error in a mod is logged and counted and the game goes on', () {
    mod('bad', {
      'init.lua': 'local t = nil\nt.x = 1',
      'scripts/Subtitle.lua': 'local x = = 3',
    });
    mod('good', {'init.lua': '_G.good = true'});
    final g = start();
    ticks(g, 60);
    expect(errors().toSet(), hasLength(2));
    expect(shown(g, 'bad', 'errors'), errors().length);
    expect(shown(g, 'bad', 'text'), startsWith('bad/init.lua:2:'));
    expect(shown(g, 'bad', 'stopped'), isFalse);
    expect(global(g, 'good'), isTrue);
    expect(g.prismUi!.model.isOpen('subtitle'), isTrue);
  }, skip: skip);

  for (final (name, file, text) in [
    ('at the boot', 'init.lua', 'while true do end'),
    ('in a hook', 'scripts/Subtitle.lua', 'repeat until false'),
    (
      'behind pcall',
      'init.lua',
      'while true do pcall(function() while true do end end) end',
    ),
    (
      'on each tick',
      'init.lua',
      'local _, Mod = ... Mod.EveryTick(function() while true do end end)',
    ),
  ]) {
    test('an endless loop $name stops the mod alone', () {
      mod('loop', {file: text});
      mod('good', {
        'init.lua': '''
local _, Mod = ...
_G.n = 0
Mod.EveryTick(function() _G.n = _G.n + 1 end)
''',
      });
      final g = start();
      ticks(g, 60);
      expect(shown(g, 'loop', 'stopped'), isTrue);
      expect(shown(g, 'loop', 'text'), isNotEmpty);
      expect(global(g, 'n'), 59.0);
      expect(g.prismUi!.model.isOpen('subtitle'), isTrue);
      expect(shown(g, 'good', 'errors'), isNull);
    }, skip: skip);
  }

  test('options and pause entries reach a mod in play', () {
    mod('one', {
      'options.yml': '''
- id: size
  label: Size
  kind: slider
  min: 0
  max: 10
  step: 1
  default: 3
''',
      'init.lua': '''
local PrismUI, Mod = ...
_G.size = Mod.Option("size")
Mod.EveryTick(function() _G.size = Mod.Option("size") end)
Mod.PauseEntry("Chart", "chart")
PrismUI.OnInput("chart", function(item, action, value)
  _G.input = (_G.input or "") .. item .. ":" .. action .. " "
end)
''',
    });
    final g = start();
    ticks(g, 5);
    expect(errors(), isEmpty);
    expect(global(g, 'size'), 3.0);
    expect(shown(g, 'one#pause0', 'label'), 'Chart');
    expect(shown(g, 'one#pause0', 'screen'), 'one.chart');
    final ui = g.prismUi!;
    ui
      ..post(UiEvent('player_mods', 'one', 'option:size', 7.0))
      ..post(UiEvent('player_mods', 'one#pause0', 'press'));
    ticks(g, 2);
    expect(global(g, 'size'), 7.0);
    expect(ui.model.isOpen('one.chart'), isTrue);
    ui
      ..post(UiEvent('one.chart', 'row', 'press'))
      ..post(UiEvent('one.chart', '', 'close'));
    ticks(g, 2);
    expect(global(g, 'input'), ':open row:press :close ');
    expect(ui.model.isOpen('one.chart'), isFalse);
  }, skip: skip);

  test('the player asks for the dialog nodes that ran', () {
    mod('one', {'init.lua': ''});
    final g = start();
    // The first dialog of the scene comes after half a minute.
    ticks(g, 2400);
    void ask() {
      g.prismUi!.post(const UiEvent(modsScreen, ranItem, 'ask', 'saveslot1'));
      ticks(g, 2);
    }

    ask();
    final log = g.events.store('_saveslot1_id.estore')!;
    final nodes = '${shown(g, ranItem, 'nodes')}';
    expect(shown(g, ranItem, 'n'), 1);
    expect(nodes, episodeNodes(log).map(hex64).join());
    expect(nodes.length, greaterThan(16));
    ask();
    expect(shown(g, ranItem, 'n'), 2);
  }, skip: skip);

  test('messages to and from the player script', () {
    mod('one', {
      'init.lua': '''
local _, Mod = ...
Mod.Send("ready", {list = {1, "two"}, on = true})
Mod.OnMessage(function(name, v)
  _G.got = name .. " " .. v.x .. " " .. v.t
  Mod.Send("back", v.x + 1)
end)
_G.bad = select(2, pcall(Mod.Send, "f", print))
''',
    });
    final g = start();
    ticks(g, 2);
    expect(errors(), isEmpty);
    Object? out(String key) => shown(g, 'one#out', key);
    // The game makes several Lua states as it boots, each with an init.lua.
    final n = (out('n')! as double).toInt();
    expect(jsonDecode('${out('m$n')}'), [
      n,
      'ready',
      {
        'list': [1, 'two'],
        'on': true,
      },
    ]);
    expect('${global(g, 'bad')}', contains('Mod.Send: a function is no value'));
    g.prismUi!.post(
      UiEvent('player_mods', 'one', 'message:set', '{"x":2.5,"t":"\u00e9"}'),
    );
    ticks(g, 2);
    expect(global(g, 'got'), 'set 2.5 \u00c3\u00a9');
    expect(out('n'), n + 1);
    expect(jsonDecode('${out('m${n + 1}')}'), [n + 1, 'back', 3.5]);
    // The functions and the count are part of a snapshot.
    final reg = gameSnapRegistry();
    final b = start()..readSnapshot(reg, g.writeSnapshot(reg));
    b.prismUi!.post(
      UiEvent('player_mods', 'one', 'message:set', '{"x":3,"t":""}'),
    );
    ticks(b, 2);
    expect(shown(b, 'one#out', 'n'), n + 2);
  }, skip: skip);

  test('a snapshot keeps the mods and is refused with other mods', () {
    const counter = '''
local _, Mod = ...
local n = 0
Mod.EveryTick(function() n = n + 1 _G.n = n end)
''';
    mod('one', {'init.lua': counter});
    mod('loop', {'init.lua': 'while true do end'});
    final reg = gameSnapRegistry();
    final a = start();
    ticks(a, 30);
    final bytes = a.writeSnapshot(reg);
    final b = start()..readSnapshot(reg, bytes);
    ticks(b, 5);
    expect(global(b, 'n'), 34.0);
    expect(shown(b, 'loop', 'stopped'), isTrue);
    expect(shown(b, 'loop', 'errors'), 1.0);
    PlayerMods.setOn('loop', false);
    expect(() => start().readSnapshot(reg, bytes), throwsA(isA<SnapError>()));
  }, skip: skip);

  test('a route lists its mods and replays with its options', () {
    mod('one', {
      'options.yml':
          '- id: fast\n  label: Fast\n  kind: toggle\n  default: false\n',
      'init.lua': 'local _, Mod = ... _G.fast = Mod.Option("fast")',
    });
    PlayerMods.setOption('one', 'fast', true);
    final recorder = InputRecorder(start(), seed: 1);
    final header = jsonDecode(recorder.lines.first) as Map<String, Object?>;
    final listed = (header['mods']! as List).single as Map;
    expect(listed['id'], 'one');
    expect(listed['version'], '1.0');
    expect(listed['options'], {'fast': true});
    PlayerMods.setOption('one', 'fast', false);
    final g = start();
    ticks(g, 1);
    expect(global(g, 'fast'), isFalse);
    g.extensions.routeStarted(header);
    expect(g.prismUi!.mods!.runs.single.options, {'fast': true});
    g.extensions.routeStarted({
      'mods': [
        {'id': 'other', 'hash': 'x'},
      ],
    });
    expect(lines, contains(contains('was recorded')));
  }, skip: skip);

  test('a recording and a snapshot name the program of a mod', () {
    ModTrust.path = '${root.path}/../trusted.json';
    addTearDown(() => ModTrust.path = null);
    mod('one', {
      'metadata.yml':
          'title: One\napi: 1\nversion: "1.0"\ndependencies: [s1, s2]\n'
          'program: {api: ${ModProgram.lecternApi}, '
          'dart: ${ModProgram.lecternDart}}\n',
      'program.dill': 'first',
    });
    final m = PlayerMods.all().singleWhere((m) => m.id == 'one');
    ModTrust.add(m.dir, m.programHash);
    PlayerMods.forget();
    PlayerMods.setOn('one', true);
    final g = start();
    final header =
        jsonDecode(InputRecorder(g, seed: 1).lines.first)
            as Map<String, Object?>;
    final listed = (header['mods']! as List).single as Map;
    expect(listed['version'], '1.0');
    expect(listed['program'], m.programHash.substring(0, 16));
    final key = g.prismUi!.mods!.key;
    expect(key, contains('one 1.0'));
    // Another program gives another name in both, and a replay says so.
    File('${m.dir}/program.dill').writeAsStringSync('second');
    PlayerMods.forget();
    final other = PlayerMods.all().singleWhere((m) => m.id == 'one');
    ModTrust.add(other.dir, other.programHash);
    PlayerMods.forget();
    final h = start();
    expect(h.prismUi!.mods!.key, isNot(key));
    h.extensions.routeStarted(header);
    expect(lines, contains(contains('was recorded with the mod one')));
    h.extensions.routeStarted({
      'programs': [
        {'id': 'hdr', 'program': '0123456789abcdef'},
      ],
    });
    expect(lines, contains(contains('recorded with the program hdr')));
  }, skip: skip);
}
