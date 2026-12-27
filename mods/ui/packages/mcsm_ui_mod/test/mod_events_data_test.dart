@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:test/test.dart';

import 'plain_game.dart';

/// The events `choice` and `note` and the example mod Dialog Log over a
/// recorded run of the treasure room.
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
  late List<String> lines;
  setUp(() {
    folder = plainGame(game, addTearDown);
    File('${folder.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
    root = Directory.systemTemp.createTempSync('mod_events');
    PlayerMods.shipped = false;
    PlayerMods.root = root.path;
    lines = [];
  });
  tearDown(() {
    PlayerMods.root = null;
    root.deleteSync(recursive: true);
  });

  void write(String id, String name, String text) =>
      File('${root.path}/$id/$name')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);

  void example() {
    const id = 'dialog_log';
    final from = Directory('$repo/mods/examples/$id');
    for (final e in from.listSync(recursive: true).whereType<File>()) {
      write(
        id,
        slashed(e.path).substring(slashed(from.path).length + 1),
        e.readAsStringSync(),
      );
    }
    PlayerMods.add(id, on: true);
  }

  /// Replays a recorded run of the room. [each] sees the game after each
  /// tick.
  GameSession play(String route, {void Function(GameSession g)? each}) {
    final replay = InputReplay.parse(
      utf8.decode(
        gzip.decode(
          File(
            '$repo/packages/mcsm_game/test/fixtures/treasure_room/'
            '${route}_route.jsonl.gz',
          ).readAsBytesSync(),
        ),
      ),
    );
    late final GameSession g;
    g = GameSession(
      '${folder.path}/$episode',
      time: () => replay.seed + g.clock.floor(),
      dt: 1 / 30,
      log: lines.add,
    );
    replay.bootWindow(g);
    bootStart(g, replay.start!);
    while (g.sliceEnded == null) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      g.extensions.afterTick(g);
      each?.call(g);
    }
    return g;
  }

  /// A session at the start of the recorded run without its input.
  GameSession start() {
    late final GameSession g;
    g = GameSession(
      '${folder.path}/$episode',
      time: () => 1793318400 + g.clock.floor(),
      dt: 1 / 30,
      log: lines.add,
    );
    g.bootDebugEntry(g.bootEpisodeSet, 'OrderHallTreasureRoom201', null);
    return g;
  }

  void ticks(GameSession g, int n) {
    for (var i = 0; i < n; i++) {
      g.tick(1 / 30);
      g.extensions.afterTick(g);
    }
  }

  Iterable<String> said(String id) => [
    for (final l in lines)
      if (l.startsWith('mod $id: ')) l.substring(id.length + 6),
  ];
  Iterable<String> errors() => lines.where((l) => l.startsWith('ScriptError'));

  const metadata = 'title: two\nversion: "1.0"\napi: 1\ndependencies: [s2]\n';
  const teller = '''
local _, Mod = ...
local function tell(name)
  Mod.On(name, function(c)
    local texts = {}
    for i, o in ipairs(c.options) do texts[i] = o.number .. (o.number == c.option and "*" or "") end
    Mod.Log(name .. " " .. c.dialog .. "#" .. c.node .. " " .. table.concat(texts, " ") .. " " .. tostring(c.note))
  end)
end
tell("choice")
tell("note")
''';

  test('a recorded run gives its choices and notes and stays as it is '
      'without mods', () {
    List<String> log(GameSession g) => [
      for (final l in g.runtime.log.lines) jsonEncode(l),
    ];

    final plain = log(play('branch-1'));
    example();
    write('two', 'metadata.yml', metadata);
    write('two', 'init.lua', teller);
    write('two', 'player.lua', '');
    PlayerMods.add('two', on: true);
    final sent = <int, List<Object?>>{};
    final g = play(
      'branch-1',
      each: (g) {
        final item = g.prismUi!.model.screens['player_mods']?.items['#events'];
        for (final v in item?.values.values ?? const <Object?>[]) {
          if (v is String) {
            final e = jsonDecode(v) as List;
            sent[e[0] as int] = e.sublist(1);
          }
        }
      },
    );
    expect(errors(), isEmpty);
    expect(log(g), plain);

    final events = said('two').toList();
    final own = [
      for (final l in g.runtime.log.lines)
        if (l['type'] == 'choice') (l['index']! as int) + 1,
    ];
    expect(own, hasLength(4));
    final id = RegExp(
      r'^choice env_\w+#[0-9a-f]{16} (1\*?) (2\*?) (3\*?) 4 nil$',
    );
    final choices = events.where((e) => e.startsWith('choice')).toList();
    expect(choices, everyElement(matches(id)));
    expect([
      for (final c in choices) int.parse(RegExp(r'(\d)\*').firstMatch(c)![1]!),
    ], own);
    // The last choice of the four has a note.
    expect(events, hasLength(5));
    expect(
      events.last,
      '${choices.last.replaceFirst('choice', 'note').replaceFirst('nil', '')}'
      'They will remember that.',
    );
    // The player scripts get the same ones.
    expect(sent.keys, [1, 2, 3, 4, 5]);
    expect(
      [for (final e in sent.values) e[0]],
      [for (final e in events) e.split(' ').first],
    );
    expect((sent[5]![1]! as Map)['note'], 'They will remember that.');

    // The game made its Lua anew at the end, and the log has all of it.
    g.prismUi!.post(UiEvent('player_mods', 'dialog_log#pause0', 'press'));
    ticks(g, 2);
    expect(errors(), isEmpty);
    final m = g.prismUi!.model;
    Object? at(int n, String key) =>
        m.get('dialog_log.main', 'entries#$n', key);
    final entries = m.screens['dialog_log.main']!.items.keys
        .where((k) => k.startsWith('entries#'))
        .length;
    expect(at(entries, 'kind'), 'scene');
    expect(at(entries, 'text'), 'Order Hall Treasure Room');
    expect(at(entries - 1, 'who'), 'Lukas');
    expect(at(entries - 1, 'color'), matches(RegExp(r'^#[0-9a-f]{6}$')));
    final stops = [
      for (var i = 1; i <= 4; i++)
        (m.get('dialog_log.main', 'choices#$i', 'at')! as double).toInt(),
    ];
    expect(stops, orderedEquals([...stops]..sort()));
    for (final n in stops) {
      expect(at(n, 'kind'), 'choice');
      expect(at(n, 'o4'), '...');
      expect(at(n, 's4'), 'other');
    }
    expect(at(stops.first, 'note'), 'They will remember that.');
    expect(at(stops[1], 'note'), '');
    // A speaker's second line in a row has no name.
    final again = [
      for (var i = 1; i < entries; i++)
        if (at(i, 'kind') == 'line' && at(i, 'who') == null) i,
    ];
    expect(again, isNotEmpty);
    for (final i in again) {
      expect(at(i, 'color'), at(i + 1, 'color'));
    }
  }, skip: skip);

  test('the option that the time runs out on', () {
    write('two', 'metadata.yml', metadata);
    write('two', 'init.lua', teller);
    PlayerMods.add('two', on: true);
    final g = start();
    for (var i = 0; i < 60 * 30 && said('two').isEmpty; i++) {
      ticks(g, 1);
    }
    expect(errors(), isEmpty);
    expect(said('two').single, endsWith(' 1 2 3 4* nil'));
  }, skip: skip);

  test('kept values and waiting events are part of a snapshot', () {
    write('two', 'metadata.yml', metadata);
    write('two', 'init.lua', '''
local _, Mod = ...
if not Mod.Get("list") then
  Mod.Set("list", {1, {name = "two"}})
  Mod.Set("gone", 5)
  Mod.Set("gone", nil)
end
_G.kept = Mod.Get("list")[2].name .. tostring(Mod.Get("gone"))
_G.big = select(2, pcall(Mod.Set, "big", ("x"):rep(1100000)))
_G.wrong = select(2, pcall(Mod.On, "chioce", print))
_G.episode = Mod.Episode().id
Mod.On("choice", function(c) _G.picked = c.option end)
''');
    PlayerMods.add('two', on: true);
    final g = start();
    ticks(g, 2);
    Object? global(GameSession g, String name) => g.lua.vm.globals.get(name);
    expect(errors(), isEmpty);
    expect(global(g, 'kept'), 'twonil');
    expect('${global(g, 'big')}', contains('at most 1 MB'));
    expect('${global(g, 'wrong')}', contains("no event 'chioce'"));
    expect(global(g, 'episode'), episode);
    final events = g.prismUi!.mods!.events;
    for (var i = 0; i < 60 * 30 && events.pending.isEmpty; i++) {
      ticks(g, 1);
    }
    expect(events.pending, hasLength(1));
    final reg = gameSnapRegistry();
    final b = start()..readSnapshot(reg, g.writeSnapshot(reg));
    expect(global(b, 'picked'), isNull);
    ticks(b, 1);
    expect(global(b, 'picked'), 4.0);
    expect(b.prismUi!.mods!.runs.single.kept, {'list': '[1.0,{"name":"two"}]'});
    ticks(b, 1);
    expect(b.prismUi!.mods!.events.pending, isEmpty);
  }, skip: skip);
}
