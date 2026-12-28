@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show luaOfJson;
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:test/test.dart';

/// The episode of the chart, another one for a trial.
final _episode = Platform.environment['FLOW_EPISODE'] ?? 'ep201';
final _slice = convertedSlice(_episode, season: 's${_episode[2]}');
const _mod = '../../mods/flowchart';

/// The chapters of the chart, or those of another file for a trial.
final _chapters =
    Platform.environment['FLOW_CHAPTERS'] ?? '$_mod/story/$_episode.lua';

/// The mod's Lua with a `Player` that keeps the values of the screens.
final class _Mod {
  _Mod(this.story, StoryRun run) : taken = run.taken, ran = run.ran {
    final player = LuaTable();
    void fn(String name, int Function(LuaThread L) f) =>
        player.set(luaString(name), LuaNative(f, name));
    File file(String path) =>
        path == 'story/$_episode.lua' ? File(_chapters) : File('$_mod/$path');
    int give(LuaThread L, Object? v) {
      L.push(luaOfJson(v));
      return 1;
    }

    fn('Read', (L) {
      final f = file(luaText(L.checkString(1)));
      return give(L, f.existsSync() ? f.readAsStringSync() : null);
    });
    fn('Require', (L) {
      final path = luaText(L.checkString(1));
      if (shorter && path.startsWith('story/')) {
        final f = File(_chapters).readAsStringSync();
        final chunk = vm.load(
          utf8.encode(
            'local all = (function() $f end)() return {all[1], all[2]}',
          ),
          '=short',
        );
        L.push(vm.call(chunk, const []).first);
        return 1;
      }
      final out = vm.call(_load(file(path), path), [player]);
      L.push(out.firstOrNull);
      return 1;
    });
    fn('OnInput', (L) {
      inputs[luaText(L.checkString(1))] = L.arg(2)! as LuaFunction;
      return 0;
    });
    for (final name in ['MenuEntry', 'PauseEntry', 'On', 'Points', 'Log']) {
      fn(name, (_) => 0);
    }
    fn('Open', (L) {
      open.add(luaText(L.checkString(1)));
      return 0;
    });
    fn('IsOpen', (L) => give(L, open.contains(luaText(L.checkString(1)))));
    fn('Session', (L) => give(L, session));
    fn('SetItem', (L) {
      final item = items.putIfAbsent(
        '${luaText(L.checkString(1))}.${luaText(L.checkString(2))}',
        () => {},
      );
      final v = L.arg(4);
      item[luaText(L.checkString(3))] = v is String ? luaText(v) : v;
      return 0;
    });
    fn(
      'Episodes',
      (L) => give(L, [
        for (final (s, n) in [(1, 8), (2, 5)])
          for (var i = 1; i <= n; i++)
            {'id': 'ep${s}0$i', 'season': s, 'number': i, 'title': 'Title $i'},
      ]),
    );
    fn(
      'Playthroughs',
      (L) => give(
        L,
        L.checkNumber(1) != int.parse(_episode[2])
            ? null
            : [
                {
                  'id': 'saveslot1.bundle',
                  'finished': [_episode],
                  'saves': <Object>[],
                },
              ],
      ),
    );
    fn(
      'Story',
      (L) => give(L, [
        for (final c in story.choices)
          {
            'id': c.id,
            'dialog': c.dialog,
            'speaker': c.speaker,
            'color': c.color,
            'question': c.question,
            'save': save,
            'taken': switch (taken[c.id]) {
              final n? => n + 1,
              _ => null,
            },
            'options': [
              for (final o in c.options)
                {
                  'text': o.text,
                  'note': o.note,
                  'readers': o.readers,
                  'episodes': o.episodes,
                },
            ],
          },
      ]),
    );
    fn('Ran', (L) {
      final node = luaText(L.checkString(3)).split('#').last;
      return give(L, ran.contains(parseHex64(node)));
    });
    fn('AskedBy', (L) {
      final node = luaText(L.checkString(2)).split('#').last;
      return give(L, story.carried[parseHex64(node)] ?? const []);
    });
    fn('Start', (L) {
      if (refusal case final why?) L.luaError('Player.Start: $why');
      final t = L.arg(1)! as LuaTable;
      double? of(String key) => t.get(luaString(key)) as double?;
      started.add((of('copy')?.toInt(), of('point')?.toInt()));
      return 0;
    });
    vm.call(_load(file('player.lua'), 'player.lua'), [player]);
  }

  /// Gives the first two chapters of the episode alone.
  bool shorter = false;

  final EpisodeStory story;
  final Map<String, int> taken;
  final Set<int> ran;
  final inputs = <String, LuaFunction>{};
  final items = <String, Map<String, Object?>>{};
  final open = <String>{};

  /// The save before each choice, and the reason why no start goes on.
  int? save;
  String? refusal;

  /// The running episode, or null in the main menu.
  Map<String, Object?>? session;

  /// The `copy` and the `point` of each start.
  final started = <(int?, int?)>[];

  final vm = LuaVm(
    config: LuaProfile.minecraft2,
    host: MemoryLuaHost(),
    compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
  );

  LuaFunction _load(File f, String name) =>
      vm.load(f.readAsBytesSync(), '=$name', meter: vm.meters['flowchart']);

  void event(String screen, String item, String action) =>
      vm.call(inputs[screen]!, [luaString(item), luaString(action), null]);

  /// The rows of the list [name] of the chart.
  List<Map<String, Object?>> rows(String name) => [
    for (var i = 1; items['chart.$name#$i'] != null; i++)
      if (items['chart.$name#$i']!.values.any((v) => v != null))
        items['chart.$name#$i']!,
  ];

  /// Writes the values of [screen] as the trial of the drawn screen reads
  /// them.
  void dump(String screen, String path) => File(path).writeAsStringSync(
    jsonEncode({
      'screen': screen,
      'items': {
        for (final MapEntry(:key, :value) in items.entries)
          if (key.startsWith('$screen.'))
            key.substring(screen.length + 1): {
              for (final e in value.entries)
                if (e.value != null) e.key: e.value,
            },
      },
    }),
  );
}

/// The example mod's chart over Season Two's first episode.
void main() {
  late final EpisodeStory story;
  setUpAll(() {
    final all = [
      for (var i = 1; i <= 8; i++) 'ep10$i',
      for (var i = 1; i <= 5; i++) 'ep20$i',
    ];
    story = EpisodeStory.read(
      _slice,
      jsonDecode(sliceGameFile(_slice, 'cooked/branches.json')!.readAsString())
          as Map,
      later: [
        for (final id in all.skip(all.indexOf(_episode) + 1))
          (
            id: id,
            season: int.parse(id[2]),
            slice: convertedSlice(id, season: 's${id[2]}'),
          ),
      ],
    );
  });

  test('the chart draws the path, and a trial writes it', () {
    final log = Platform.environment['FLOW_LOG'];
    final run = log == null
        ? StoryRun({'env_orderHallTreasureRoom_intro#c436d06c48a41671': 1}, {})
        : story.run(
            EventStore.fromJson(
              jsonDecode(File(log).readAsStringSync()) as Map,
            ),
            'Minecraft${_episode.substring(2)}',
            int.parse(_episode.substring(4)),
          );
    final m = _Mod(story, run);
    m.vm.meters.defaultLimit = 1000000;
    m.event('episodes', '', 'open');
    final meter = m.vm.meters['flowchart']..refill();
    m.event('episodes', 'rows#1', 'e1');
    // The pause menu opens the chart within one frame of play.
    stdout.writeln('steps ${meter.limit - meter.left}');
    expect(m.open, contains('chart'));
    expect(m.rows('nodes'), isNotEmpty);
    // A chart with fewer chapters takes every value of the rows before it.
    m.event('chart', '', 'close');
    final before = m.rows('strip').length;
    m.shorter = true;
    m.event('episodes', 'rows#1', 'e1');
    expect(m.rows('strip').length, lessThan(before));
    expect(m.rows('nodes').last['label'], isNotNull);
    m.shorter = false;
    m.event('episodes', 'rows#1', 'e1');
    if (Platform.environment['FLOW_OUT'] case final out?) {
      m
        ..dump('chart', '$out/chart.json')
        ..dump('episodes', '$out/episodes.json');
      stdout.writeln(
        '${m.rows('nodes').length} boxes, ${m.rows('lines').length} wires',
      );
    }
  });

  test('Play From Here starts at the second press, from the save before the '
      'choice or without one from the place of the chapter, and says why a '
      'start does not go on', () {
    final m = _Mod(
      story,
      StoryRun({'env_orderHallTreasureRoom_intro#c436d06c48a41671': 1}, {}),
    )..save = 12;
    m.vm.meters.defaultLimit = 1000000;
    Object? text(String key) => m.items['chart.pick']![key];
    void open() => m
      ..event('episodes', '', 'open')
      ..event('episodes', 'rows#1', 'e1');
    open();
    m.event('chart', 'nodes#1', 'press');
    expect(m.started, isEmpty);
    m.event('chart', 'nodes#1', 'press');
    expect(m.started, [(12, null)]);
    m.save = null;
    open();
    m
      ..event('chart', 'nodes#1', 'press')
      ..event('chart', 'nodes#1', 'press');
    expect(m.started.last.$1, isNull);
    expect(m.started.last.$2, isNotNull);
    // In play Lectern asks itself.
    m
      ..session = {'episode': _episode, 'playthrough': 'saveslot1.bundle'}
      ..event('chart', 'nodes#2', 'press');
    expect(m.started, hasLength(3));
    m.session = null;
    m
      ..refusal = 'the episode cannot be played as it is'
      ..event('chart', 'nodes#1', 'press')
      ..event('chart', 'nodes#1', 'press');
    expect(m.started, hasLength(3));
    expect(text('line'), 'The episode cannot be played as it is.');
  });
}
