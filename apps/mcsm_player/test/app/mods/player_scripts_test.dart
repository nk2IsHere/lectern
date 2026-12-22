import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show luaSnapCounters;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_scripts.dart';
import 'package:mcsm_player/src/app/mods/scripts/player_store.dart';
import 'package:mcsm_player/src/app/mods/session_mod_errors.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

final class _Session implements ScriptSession {
  _Session(this.slice);

  final model = UiModel();
  final _replica = UiReplica();
  final posted = <UiEvent>[];

  /// The game sends the values of [body] as its Lua does.
  void game(void Function(UiModel m) body) {
    model.open(modsScreen);
    body(model);
    _replica.apply(model.takeDelta()!);
  }

  void message(String mod, int n, String name, Object? value) => game(
    (m) => m
      ..set(
        modsScreen,
        '$mod#out',
        'm${n % modMessages}',
        jsonEncode([n, name, value]),
      )
      ..set(modsScreen, '$mod#out', 'n', n.toDouble()),
  );

  @override
  final String slice;
  @override
  String get episode => 'ep901';
  @override
  String? scene, camera;
  @override
  bool paused = false;
  @override
  int saves = 0;
  @override
  double time = 0;
  @override
  String? get playthrough => 'saveslot2.bundle';
  @override
  UiScreen? get mods => _replica.screens[modsScreen];
  @override
  void post(UiEvent e) => posted.add(e);
}

/// The player scripts of the mods.
void main() {
  late Directory tmp;
  late String root, slice;
  late List<String> lines;
  late PlayerScripts scripts;

  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A mod that is on, whose global `log` writes into the log.
  void mod(String id, String player, {String more = '', String deps = 's9'}) {
    write(
      'mods/$id/metadata.yml',
      'title: $id\nversion: "1.0"\napi: 1\ndependencies: [$deps]\n$more',
    );
    write('mods/$id/player.lua', 'local Player = ...\n$player');
    PlayerMods.setOn(id, true);
  }

  /// The texts of `Player.Log` of [id].
  List<String> logged(String id) => [
    for (final l in lines)
      if (l.startsWith('mod $id: ') && !l.endsWith('player.lua starts'))
        l.substring('mod $id: '.length),
  ];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('player_scripts');
    root = slashed(tmp.path);
    write('game/s9/metadata.yml', 'order: 1\n');
    write('game/ep901/metadata.yml', 'dependencies: [s9]\n');
    slice = '$root/game/ep901';
    PlayerMods.root = '$root/mods';
    lines = [];
    scripts = PlayerScripts(log: lines.add);
  });

  tearDown(() {
    scripts.flush();
    SessionModErrors.dropPlayer();
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    tmp.deleteSync(recursive: true);
  });

  test('without a player.lua there is no script', () {
    write('mods/one/metadata.yml', 'title: One\napi: 1\ndependencies: [s9]\n');
    PlayerMods.setOn('one', true);
    scripts.menuShown();
    expect(scripts.runs, isEmpty);
    expect(lines, isEmpty);
  });

  test('the events of a session', () {
    mod('one', '''
for _, e in ipairs({"menu", "session", "sessionEnd", "scene", "cut", "pause",
    "resume", "saved", "episodeEnd"}) do
  Player.On(e, function(a)
    if type(a) == "table" then a = a.episode .. " " .. a.playthrough end
    Player.Log(e .. " " .. tostring(a))
  end)
end
Player.On("frame", function(dt) Player.Log("frame " .. dt) end)
Player.Log(tostring(Player.Session()))
''');
    scripts.menuShown();
    expect(logged('one'), ['nil', 'menu nil']);
    lines.clear();
    final s = _Session(slice);
    scripts.opened(s);
    s
      ..scene = 'a.scene'
      ..camera = 'cam_1';
    scripts.frame(0.5);
    s.camera = 'cam_2';
    scripts.frame(0.5);
    s
      ..paused = true
      ..saves = 1;
    scripts
      ..frame(0)
      ..frame(0);
    s.paused = false;
    scripts
      ..frame(0.25)
      ..ended('ep902')
      ..closed(s)
      ..frame(1);
    expect(logged('one'), [
      'session ep901 saveslot2.bundle',
      'scene a.scene',
      'frame 0.5',
      'cut cam_2',
      'frame 0.5',
      'saved nil',
      'pause nil',
      'resume nil',
      'frame 0.25',
      'episodeEnd ep902',
      'sessionEnd nil',
    ]);
  });

  test('a restart ends the old session before the new one starts', () {
    mod('one', '''
Player.On("session", function() Player.Log("start") end)
Player.On("sessionEnd", function() Player.Log("end") end)
''');
    scripts.menuShown();
    final a = _Session(slice), b = _Session(slice);
    scripts
      ..opened(a)
      ..opened(b)
      ..closed(a);
    expect(logged('one'), ['start', 'end', 'start']);
    expect(scripts.session, same(b));
  });

  test('the menu ends a session that is still open', () {
    mod('one', '''
Player.On("menu", function() Player.Log("menu") end)
Player.On("sessionEnd", function() Player.Log("end") end)
''');
    final s = _Session(slice);
    scripts
      ..menuShown()
      ..opened(s)
      ..menuShown()
      ..closed(s);
    expect(logged('one'), ['menu', 'end', 'menu']);
  });

  test('a mod for another season gets no event of the session', () {
    mod('other', deps: 's8', '''
Player.On("menu", function() Player.Log("menu") end)
Player.On("session", function() Player.Log("session") end)
Player.On("frame", function() Player.Log("frame") end)
''');
    scripts.menuShown();
    final s = _Session(slice);
    scripts
      ..opened(s)
      ..frame(0.1)
      ..closed(s);
    expect(logged('other'), ['menu']);
  });

  test('messages go both ways', () {
    mod('one', '''
Player.On("message", function(name, v)
  Player.Log(name .. " " .. (type(v) == "table" and v.a[2] or tostring(v)))
end)
Player.Log(tostring(Player.Send("early", 1)))
Player.On("session", function()
  Player.Log(tostring(Player.Send("set", {x = 1, on = true, t = "é"})))
end)
''');
    scripts.menuShown();
    final s = _Session(slice);
    scripts.opened(s);
    expect(logged('one'), ['false', 'true']);
    final e = s.posted.single;
    expect((e.screen, e.item, e.action), (modsScreen, 'one', 'message:set'));
    expect(jsonDecode('${e.value}'), {'x': 1, 'on': true, 't': 'é'});
    lines.clear();
    s
      ..message('one', 1, 'a', 1.5)
      ..message('one', 2, 'b', {
        'a': [1, 'two'],
      });
    scripts
      ..frame(0.1)
      ..frame(0.1);
    expect(logged('one'), ['a 1.5', 'b two']);
    lines.clear();
    for (var i = 3; i <= modMessages + 5; i++) {
      s.message('one', i, 'n', i);
    }
    scripts.frame(0.1);
    expect(logged('one').first, '3 messages were lost');
    expect(logged('one'), hasLength(modMessages + 1));
    expect(logged('one').last, 'n ${modMessages + 5}');
  });

  test('values stay between two starts', () {
    const text = '''
local n = Player.Get("n") or 0
Player.Set("n", n + 1)
Player.Set("list", {1, {deep = "ü"}})
Player.Set("gone", 1)
Player.Set("gone", nil)
Player.Log(n .. " " .. Player.Get("list")[2].deep)
''';
    mod('one', text);
    scripts.menuShown();
    PlayerScripts(log: lines.add).menuShown();
    expect(logged('one'), ['0 ü', '1 ü']);
    final file = File('$root/mods/.data/one.json');
    expect(jsonDecode(file.readAsStringSync()), {
      'n': 2,
      'list': [
        1,
        {'deep': 'ü'},
      ],
    });
    expect([for (final m in PlayerMods.all()) m.id], ['one']);
  });

  test('a quit during a session ends it and keeps the values', () {
    mod('one', '''
Player.On("sessionEnd", function() Player.Set("ended", true) end)
''');
    scripts
      ..menuShown()
      ..opened(_Session(slice))
      ..quit();
    final file = File('$root/mods/.data/one.json');
    expect(jsonDecode(file.readAsStringSync()), {'ended': true});
    expect(scripts.session, isNull);
  });

  test('a store refuses more than its size and values that are no data', () {
    final store = PlayerStore('$root/x.json');
    final big = 'x' * (PlayerStore.maxSize ~/ 2);
    expect(store.set('a', big), isTrue);
    expect(store.set('b', big), isFalse);
    expect(store.get('b'), isNull);
    expect(store.set('a', null), isTrue);
    expect(store.set('b', big), isTrue);
    store.flush();
    expect(PlayerStore('$root/x.json').get('b'), big);
    write('x.json', '{');
    expect(PlayerStore('$root/x.json').get('b'), isNull);

    mod('one', '''
local function try(f, ...) Player.Log(select(2, pcall(f, ...))) end
try(Player.Set, "f", print)
try(Player.Set, "m", {1, x = 2})
try(Player.Set, "i", 1 / 0)
local t = {} t.t = t
try(Player.Set, "t", t)
''');
    scripts.menuShown();
    expect(logged('one'), [
      contains('a function is no value'),
      contains('a table is a list'),
      contains('not finite'),
      contains('nested too deep'),
    ]);
  });

  test('an error ends its call alone and shows on the Mods page', () {
    mod('one', '''
Player.On("frame", function() local x = nil; x.y = 1 end)
Player.On("frame", function() Player.Log("second") end)
''');
    mod('two', 'Player.On("frame", function() Player.Log("two") end)');
    mod('three', 'this is no Lua');
    mod('four', 'error("four fails") Player.Log("goes on")');
    mod('five', 'Player.On("nothing", function() end)');
    scripts.menuShown();
    final s = _Session(slice);
    scripts.opened(s);
    for (var i = 0; i < 30; i++) {
      scripts.frame(0.1);
    }
    scripts.closed(s);
    expect(logged('two'), hasLength(30));
    expect(
      [for (final l in logged('one')) l == 'second'].where((x) => x),
      hasLength(30),
    );
    expect(logged('one'), hasLength(50));
    expect(logged('four'), contains('goes on'));
    final e = PlayerMods.errors();
    expect(e['one']!.count, 30);
    expect(e['one']!.text, startsWith('one/player.lua:2:'));
    expect(e['one']!.stopped, isFalse);
    expect(e['two'], isNull);
    expect(e['three']!.text, startsWith('three/player.lua:2:'));
    expect(e['four']!.text, contains('four fails'));
    expect(e['five']!.text, contains("there is no event 'nothing'"));
  });

  test('a script that does not end is stopped at each place', () {
    const loop = 'while true do end';
    mod('start', loop);
    mod('menu', 'Player.On("menu", function() $loop end)');
    mod('frame', 'Player.On("frame", function() $loop end)');
    mod(
      'caught',
      'Player.On("frame", function() pcall(function() $loop end) end)',
    );
    mod('fine', 'Player.On("frame", function() Player.Log("fine") end)');
    scripts.menuShown();
    final s = _Session(slice);
    scripts
      ..opened(s)
      ..frame(0.1)
      ..frame(0.1);
    expect(
      {for (final r in scripts.runs) r.id: r.stopped != null},
      {
        'start': true,
        'menu': true,
        'frame': true,
        'caught': true,
        'fine': false,
      },
    );
    expect(logged('fine'), ['fine', 'fine']);
    expect(PlayerMods.errors()['frame']!.stopped, isTrue);
    expect(PlayerMods.errors()['frame']!.text, contains('20000 steps'));
    // The session's own errors do not hide those of the script.
    SessionModErrors(slice).screen('frame', 'a screen');
    expect(PlayerMods.errors()['frame']!.count, 2);
    expect(PlayerMods.errors()['frame']!.stopped, isTrue);
  });

  test('a change of the mods starts the scripts again', () {
    mod('one', '''
Player.Log("start " .. tostring(Player.Option("fast")))
Player.On("menu", function() Player.Log("menu") end)
Player.On("session", function() Player.Log("session") end)
Player.On("frame", function() Player.Log(tostring(Player.Option("fast"))) end)
''');
    write(
      'mods/one/options.yml',
      '- {id: fast, label: Fast, kind: toggle, default: false}\n',
    );
    PlayerMods.forget();
    scripts
      ..menuShown()
      ..sync();
    expect(logged('one'), ['start false', 'menu']);
    PlayerMods.setOption('one', 'fast', true);
    scripts.sync();
    expect(logged('one'), hasLength(2));
    PlayerMods.setOn('one', false);
    scripts.sync();
    expect(scripts.runs, isEmpty);
    PlayerMods.setOn('one', true);
    scripts.sync();
    expect(logged('one').skip(2), ['start true', 'menu']);
    lines.clear();
    scripts
      ..opened(_Session(slice))
      ..sync(force: true)
      ..frame(0.1);
    expect(logged('one'), ['session', 'start true', 'session', 'true']);
  });

  test('files of the mod, and nothing outside its folder', () {
    write('mods/one/lib/a.lua', 'n = (n or 0) + 1 return {n = n}');
    write('mods/one/note.txt', 'hello');
    write('secret.txt', 'secret');
    mod('one', '''
Player.Log(Player.Require("lib/a.lua").n + Player.Require("LIB/A.lua").n)
Player.Log(Player.Read("note.txt"))
Player.Log(tostring(Player.Read("none.txt")))
Player.Log(tostring(pcall(Player.Read, "../../secret.txt")))
Player.Log(tostring(io.open("note.txt")))
Player.Log(Player.Json("[1, 2, 3]")[3])
''');
    mod('two', 'Player.Log(tostring(n))');
    scripts.menuShown();
    expect(logged('one'), ['2', 'hello', 'nil', 'false', 'nil', '3']);
    expect(logged('two'), ['nil']);
  });

  test("the game's Lua of this isolate keeps its counters", () {
    mod('one', '''
local t = {}
for i = 1, 100 do t[i] = {} t[i].f = function() end end
Player.On("frame", function() t[#t + 1] = {tostring({})} math.random() end)
''');
    final before = luaSnapCounters();
    scripts.menuShown();
    final s = _Session(slice);
    scripts
      ..opened(s)
      ..frame(0.1);
    expect(luaSnapCounters(), before);
  });
}
