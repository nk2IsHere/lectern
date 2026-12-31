// The player scripts of the mods, the files `player.lua`. They run in one Lua
// state on the UI isolate from the start of Lectern to its end. They act on
// the game only through input, which a recording holds (docs/areas/player.md,
// "Player scripts").
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:mcsm_game/mcsm_game.dart' show CameraShift, luaString, luaText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart'
    show ModScreens, UiInput, UiInputKind, inputName;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../../menu/game_menu.dart' show MenuStart;
import '../../platform/mod_actions.dart';
import '../session_mod_errors.dart';
import 'player_api.dart';
import 'player_store.dart';
import 'script_library.dart';
import 'script_look.dart';
import 'script_screens.dart';

/// The steps that a mod's player script may take in a frame of play.
const playerFrameSteps = 20000;

/// The steps of a player script at its start, in the main menu and as a
/// session opens or ends.
const playerLongSteps = 1000000;

/// The running session as the player scripts see it.
abstract interface class ScriptSession {
  /// The folder of the session's episode.
  String get slice;

  /// The id of the episode, such as `ep201`.
  String get episode;

  /// The game's 3D scene on screen, such as `adv_ruins.scene`.
  String? get scene;

  /// The agent of the camera that the frame shows.
  String? get camera;

  bool get paused;

  /// The count of saves that the game wrote in this session.
  int get saves;

  /// The game time in seconds.
  double get time;

  /// The id of the playthrough, or null for a session without one.
  String? get playthrough;

  /// The screen [modsScreen] of the frame, null without mods.
  UiScreen? get mods;

  /// The UI models of the frame by the ids of their extensions.
  List<(String, UiReplica)> get uis;

  /// The screens of the mods in this session.
  ModScreens get screens;

  /// Sends an input to the game, which the recording holds.
  void post(UiEvent e);

  /// The game aims with its camera, such as for a click in the world.
  bool get aiming;

  /// The input, the clock and the drawn frame of the game.
  ScriptControls get controls;
}

/// The input, the clock and the drawn frame of the running game for the player
/// scripts.
abstract interface class ScriptControls {
  /// Presses the game's input [input] and lets it go after [seconds] of game
  /// time. Returns false while the game takes no input, as in the pause menu.
  bool press(UiInput input, double seconds);

  /// The game's speed by the mods, 0.1 to 8.
  double speed = 1;

  /// Whether a mod stopped the game's clock.
  bool get held;

  /// Stops the game's clock or starts it again. Returns false for a stop in
  /// the pause menu, which needs the clock.
  bool hold(bool on);

  /// Clicks the game at [at], in shares of the view from its top left.
  void click(Offset at);

  /// Runs the game without drawing to the next choice, or also to the next
  /// scene with [scene], after the frame. Returns false when it cannot.
  bool forward({required bool scene});

  /// Opens the pause menu with the question whether to leave the episode and
  /// calls [onYes] for OK. Returns false when the menu cannot open.
  bool askToLeave(void Function() onYes);

  /// Opens the pause menu at the row with the screen [screen], after which the
  /// game goes on. Returns false when the menu cannot open.
  bool pauseAt(String screen);

  /// Moves the drawn camera, null for the game's own.
  void camera(CameraShift? shift);

  /// Draws with these Graphics options in the place of the player's own, by
  /// their keys. The value null is an option's default.
  void options(Map<String, String?> options);

  /// Draws the frame through this matrix of a colour filter.
  void colors(List<double>? matrix);
}

/// The player script of one mod.
final class ScriptRun {
  ScriptRun(this.mod, this.env, this.meter, this.store);

  final PlayerMod mod;
  final LuaTable env;
  final LuaMeter meter;
  final PlayerStore store;
  String get id => mod.id;

  /// The mod's `Player` table.
  LuaTable? api;

  /// The item of [modsScreen] with the messages of the mod's Lua in the game.
  late final outItem = '${mod.id}#out';

  /// The functions of `Player.On` by the event.
  final handlers = <String, List<LuaFunction>>{};

  /// The values that the files of `Player.Require` returned.
  final required = <String, Object?>{};

  /// True when the mod applies to the running session.
  bool plays = false;

  /// The number of the last message of the mod's Lua in the game.
  int read = 0;

  int errors = 0;
  String text = '';

  /// True when the script changed the speed or stopped the clock last.
  bool ownsSpeed = false, ownsHold = false;

  /// The reason that ended the script, or null while it runs.
  String? stopped;

  /// The value of the option [id] as the Mods page has it now.
  Object? option(String id) {
    for (final m in PlayerMods.all()) {
      if (m.id == mod.id) return m.options[id];
    }
    return mod.options[id];
  }

  ModErrors get asErrors => (
    count: errors,
    text: text,
    stopped: stopped != null,
    version: mod.version,
  );
}

/// The player scripts of the mods that are on, one Lua state for all. Without
/// a `player.lua` in any of them there is no Lua state.
final class PlayerScripts {
  PlayerScripts({required void Function(String line) log}) : _log = log;

  /// The scripts of this run of Lectern, or null for a run without them.
  static PlayerScripts? shared;

  final void Function(String line) _log;
  LuaVm? _vm;

  /// The scripts, the lowest in the player's order first.
  final _runs = <ScriptRun>[];
  List<ScriptRun> get runs => _runs;

  /// The mods that [_runs] was made from.
  String _made = '';

  /// The script whose function runs.
  ScriptRun? _running;

  /// The ids and the random state of [_vm], which this isolate's other Lua
  /// states do not share.
  (int, int) _counters = luaSnapCounters();

  ScriptSession? _session;
  bool _inMenu = false;

  /// The running session, or null.
  ScriptSession? get session => _session;

  /// The screens that the scripts show.
  late final ScriptScreens screens = ScriptScreens(_input, failed);

  /// The episodes, playthroughs and choices.
  late final ScriptLibrary library = ScriptLibrary(
    changed: () => _emit('library', const [], long: true),
    log: log,
  )..ask = _askRan;

  /// The camera, the options and the colours of the drawn frame.
  final look = ScriptLook();

  /// A press of the player is the reason that a function runs.
  bool get pressed => _pressed;
  bool _pressed = false;

  void _input(ScriptRun r, LuaFunction f, UiEvent e) {
    if (_session != null && !r.plays) return;
    final v = e.value;
    // A script opens and closes its screens itself too.
    _asPress(
      e.action != 'open' && e.action != 'close',
      () => _call(r, f, [
        luaString(e.item),
        luaString(e.action),
        v is String ? luaString(v) : v,
      ]),
    );
  }

  /// Runs [body] apart. Its functions may start an episode with [press].
  void _asPress(bool press, void Function() body) {
    final before = _pressed;
    _pressed = press;
    try {
      _apart(body);
    } finally {
      _pressed = before;
    }
  }

  /// Starts the episode that a script asked for after its function returned.
  /// In play the player is asked first. Returns false when it cannot.
  bool start(MenuStart s) {
    final begin = library.onStart;
    if (begin == null) return false;
    final c = _session?.controls;
    if (c != null) return c.askToLeave(() => begin(s));
    scheduleMicrotask(() => begin(s));
    return true;
  }

  /// The state of the session at the last frame.
  String? _scene, _camera;
  bool _paused = false;
  int _saves = 0;

  /// The number of the last event of [eventsItem], -1 before the first frame
  /// of the session. A save holds the events before it.
  int _events = -1;

  /// The number of the last answer of [ranItem].
  int _ran = 0;

  void _askRan(String slot) =>
      _session?.post(UiEvent(modsScreen, ranItem, 'ask', slot));

  void log(String line) => _log(line);

  /// Starts the scripts again when the mods with a `player.lua` changed. With
  /// [force] they start again in any case, such as after a change of a file.
  void sync({bool force = false}) {
    final mods = [
      for (final m in PlayerMods.all().reversed)
        if (m.runs && m.ownFile(PlayerMods.playerFile) != null) m,
    ];
    final made = [for (final m in mods) '${m.id} ${m.version}'].join('\n');
    if (made == _made && !force) return;
    flush();
    SessionModErrors.dropPlayer();
    _made = made;
    _runs.forEach(_release);
    _runs.clear();
    ModActions.drop();
    screens.reset();
    _vm = null;
    // Without a script no later frame gives the look back.
    if (mods.isEmpty) return look.reset(_session);
    _apart(() => _start(mods));
    screens.settle();
    unawaited(screens.load(_runs));
    if (_session case final s?) {
      _join(s);
      _sessionEvent(s);
    } else if (_inMenu) {
      _emit('menu', const [], long: true);
    }
  }

  void _start(List<PlayerMod> mods) {
    final now = DateTime.now().microsecondsSinceEpoch;
    final vm = _vm = LuaVm(
      // The Lua of the scripts in the game. A file can run in both.
      config: LuaProfile.minecraft2,
      host: _Host(this),
      compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
      rng: LuaRng()..seed(now, now >> 20),
    );
    vm.meters
      ..defaultLimit = playerLongSteps
      ..maxString = modMaxString;
    for (final m in mods) {
      _runs.add(
        ScriptRun(
          m,
          LuaTable()..metatable = (LuaTable()..set('__index', vm.globals)),
          vm.meters[m.id],
          PlayerStore(m.data, log: log),
        ),
      );
    }
    for (final r in _runs) {
      log('mod ${r.id}: ${PlayerMods.playerFile} starts');
      if (r.mod.ownFile(PlayerMods.playerFile) case final f?) {
        runFile(r, PlayerMods.playerFile, f, null);
      }
    }
  }

  /// Runs the file [f] of [r] at [rel] on thread [L], or on the main thread.
  /// Returns the value that the file returned.
  Object? runFile(ScriptRun r, String rel, File f, LuaThread? L) {
    if (r.stopped != null) return null;
    final LuaFunction chunk;
    try {
      chunk = _vm!.load(
        f.readAsBytesSync(),
        '=${r.id}/$rel',
        env: r.env,
        meter: r.meter,
      );
    } on LuaLoadError catch (e) {
      failed(r, e.message);
      return null;
    } on FileSystemException catch (e) {
      failed(r, '${r.id}/$rel: ${e.message}');
      return null;
    }
    final api = r.api ??= playerTable(this, r);
    if (L == null) return _call(r, chunk, [api]);
    final top = L.getTop();
    L
      ..push(chunk)
      ..push(api);
    Object? out;
    if (L.pcall(1, 1, 0) == luaOk) {
      out = L.arg(-1);
    } else {
      failed(r, L.toStr(-1) ?? 'an error');
    }
    L.setTop(top);
    return out;
  }

  /// Calls [f] of [r] and returns its first result. An error ends the call
  /// alone.
  Object? _call(ScriptRun r, LuaFunction f, List<Object?> args) {
    if (r.stopped != null) return null;
    final before = _running;
    _running = r;
    try {
      final out = _vm!.call(f, args);
      return out.isEmpty ? null : out.first;
    } on LuaError catch (e) {
      failed(r, e.message);
    } on Object catch (e) {
      // A Dart error of a native, such as a stack that is too deep.
      failed(r, '${r.id}: $e');
    } finally {
      _running = before;
      if (r.meter.reason case final why? when r.stopped == null) {
        _stop(r, why);
      }
    }
    return null;
  }

  /// Runs [body] with the counters of the scripts' own Lua state. A session
  /// in this isolate keeps its own, on which a replay depends.
  void _apart(void Function() body) {
    final theirs = luaSnapCounters();
    luaRestoreCounters(_counters);
    try {
      body();
    } finally {
      _counters = luaSnapCounters();
      luaRestoreCounters(theirs);
    }
  }

  /// Takes back what [r] changed of the game's clock.
  void _release(ScriptRun r) {
    final c = _session?.controls;
    if (r.ownsSpeed) c?.speed = 1;
    if (r.ownsHold) c?.hold(false);
    r.ownsSpeed = r.ownsHold = false;
    look.drop(r);
  }

  /// Sets the speed for [r].
  void speed(ScriptRun r, double v) {
    _session?.controls.speed = v;
    for (final o in _runs) {
      o.ownsSpeed = identical(o, r) && v != 1;
    }
  }

  /// Stops the clock for [r] or starts it again.
  bool hold(ScriptRun r, bool on) {
    if (!(_session?.controls.hold(on) ?? false)) return false;
    for (final o in _runs) {
      o.ownsHold = identical(o, r) && on;
    }
    return true;
  }

  /// Gives a press or a release of the player's [input] to the functions of
  /// `key` or `pad`, those of the highest mod first. Returns whether one took
  /// the press.
  bool input(UiInput input, bool down) {
    final event = input.kind == UiInputKind.pad ? 'pad' : 'key';
    if (_session == null || !_wants(event)) return false;
    final name = inputName(input);
    if (name == null) return false;
    var taken = false;
    _asPress(down, () {
      final args = [luaString(name), down];
      for (var i = _runs.length - 1; i >= 0 && !taken; i--) {
        if (_runs[i].plays) taken = _emitTo(_runs[i], event, args) && down;
      }
    });
    return taken;
  }

  /// The player pressed the input of [a] or let it go. Returns whether its
  /// mod applies to the session.
  bool action(ModAction a, bool down) {
    for (final r in _runs) {
      if (_session == null || r.id != a.mod || !r.plays) continue;
      _asPress(
        down,
        () => _emitTo(r, down ? 'action' : 'actionEnd', [luaString(a.id)]),
      );
      return true;
    }
    return false;
  }

  bool _wants(String event) {
    for (var i = 0; i < _runs.length; i++) {
      if (_runs[i].plays && _runs[i].handlers.containsKey(event)) return true;
    }
    return false;
  }

  /// A run ahead that a script asked for ended for the reason [why].
  void forwarded(String why) {
    final s = _session;
    if (s == null) return;
    // The cameras on the way are no cuts.
    _camera = s.camera;
    _emit('forward', [luaString(why)], long: true);
  }

  /// Calls the functions of [event] of each script that applies. With [long]
  /// each script has [playerLongSteps] for them.
  void _emit(String event, List<Object?> args, {bool long = false}) {
    if (_runs.isEmpty) return;
    if (long) _allow(playerLongSteps);
    _apart(() {
      for (final r in _runs) {
        if (_session == null || r.plays) _emitTo(r, event, args);
      }
    });
    if (long) {
      _allow(playerFrameSteps);
      _reportAll();
    }
    if (_session == null) {
      flush();
      screens.settle();
    }
  }

  /// Returns whether one of the functions returned true.
  bool _emitTo(ScriptRun r, String event, List<Object?> args) {
    final fns = r.handlers[event];
    if (fns == null) return false;
    var out = false;
    // A function may add another one.
    for (var i = 0; i < fns.length && r.stopped == null; i++) {
      if (_call(r, fns[i], args) == true) out = true;
    }
    return out;
  }

  void _allow(int steps) {
    for (final r in _runs) {
      r.meter
        ..limit = steps
        ..refill();
    }
  }

  /// The main menu shows.
  void menuShown() {
    // The view of the ended session can go after the menu shows.
    if (_session case final s?) closed(s);
    screens.closeAll();
    // A start of the scripts here gives no event of its own.
    _inMenu = false;
    sync();
    _inMenu = true;
    _emit('menu', const [], long: true);
  }

  /// The session [s] opened. A session that a restart left is ended first.
  void opened(ScriptSession s) {
    if (_session case final old?) closed(old);
    _inMenu = false;
    screens.closeAll();
    _session = s;
    library.playing(s.episode, s.playthrough);
    _ran = 0;
    if (_runs.isEmpty) return;
    _join(s);
    _sessionEvent(s);
  }

  void _sessionEvent(ScriptSession s) {
    late final LuaTable facts;
    _apart(() => facts = sessionTable(s));
    _emit('session', [facts], long: true);
  }

  void _join(ScriptSession s) {
    final ids = {for (final m in PlayerMods.active(s.slice)) m.id};
    s.controls
      ..speed = 1
      ..hold(false);
    look.reset(s);
    for (final r in _runs) {
      r
        ..ownsSpeed = false
        ..ownsHold = false
        ..plays = ids.contains(r.id)
        ..read = 0;
    }
    _scene = _camera = null;
    _paused = false;
    _saves = s.saves;
    _events = -1;
  }

  /// The session [s] ended, unless another one runs by now.
  void closed(ScriptSession s) {
    if (!identical(s, _session)) return;
    _emit('sessionEnd', const [], long: true);
    _session = null;
    library.playing(null, null);
    flush();
  }

  /// The program is about to end.
  void quit() {
    if (_session case final s?) closed(s);
    flush();
  }

  /// A playthrough was copied, as [copy] says: its `episode`, the playthrough
  /// `from`, the new one `to` and the number of the `save`.
  void copied(Map<String, Object?> copy) {
    late final Object? facts;
    _apart(() => facts = luaOfJson(copy));
    _emit('copied', [facts], long: true);
  }

  /// The episode of the session ended and [next] is to come.
  void ended(String? next) =>
      _emit('episodeEnd', [next == null ? null : luaString(next)], long: true);

  /// A frame of the session shows, [dt] seconds of game time after the last
  /// one. The events of the frame come before `frame` itself.
  void frame(double dt) {
    final s = _session;
    if (s == null) return;
    // A program draws in the place of our screens without a script.
    if (_runs.isEmpty) return screens.feed(s, _runs);
    for (var i = 0; i < _runs.length; i++) {
      _runs[i].meter.refill();
    }
    if (s.scene case final scene? when scene != _scene) {
      _scene = scene;
      _emit('scene', [luaString(scene)]);
    }
    if (s.camera case final camera? when camera != _camera) {
      final first = _camera == null;
      _camera = camera;
      if (!first) _emit('cut', [luaString(camera)]);
    }
    if (s.saves != _saves) {
      _saves = s.saves;
      _emit('saved', const []);
    }
    if (s.paused != _paused) {
      _paused = s.paused;
      library.stale();
      _emit(_paused ? 'pause' : 'resume', const []);
    }
    if (s.mods case final m?) {
      _gameEvents(m);
      _messages(m);
      if (m.items[ranItem]?.values case final v? when _countOf(v) != _ran) {
        _ran = _countOf(v);
        library.tell('${v['nodes'] ?? ''}');
      }
    }
    if (dt > 0 && _wants('frame')) _emit('frame', [luaNumber(dt, true)]);
    screens
      ..feed(s, _runs)
      ..settle();
    look.apply(s, _runs, dt);
  }

  /// Gives the new events of the game in the screen [m] to the scripts.
  void _gameEvents(UiScreen m) {
    final item = m.items[eventsItem]?.values;
    final n = _countOf(item);
    final from = _events;
    // Without an item the game made its Lua anew since the last event.
    if (n == from || from >= 0 && item == null) return;
    _events = n;
    if (from < 0 || n < from) return;
    library.stale();
    _apart(() {
      _each(item!, from, n, (name, value) {
        for (final r in _runs) {
          if (r.plays) _emitTo(r, name, [luaOfJson(value)]);
        }
      });
    });
  }

  static int _countOf(Map<String, Object?>? item) => switch (item?['n']) {
    final double n => n.toInt(),
    _ => 0,
  };

  /// Calls [give] with the entries of [item] after the number [from] up to
  /// [n]. The item holds the last [modMessages] ones.
  static void _each(
    Map<String, Object?> item,
    int from,
    int n,
    void Function(String name, Object? value) give,
  ) {
    final first = from > n - modMessages ? from : n - modMessages;
    for (var i = first + 1; i <= n; i++) {
      final text = item['m${i % modMessages}'];
      if (text is! String) continue;
      if (jsonDecode(text) case [_, final String name, final value]) {
        give(name, value);
      }
    }
  }

  /// Gives the new messages in the screen [m] to their scripts.
  void _messages(UiScreen m) {
    for (final r in _runs) {
      if (!r.plays) continue;
      final item = m.items[r.outItem]?.values;
      final n = _countOf(item);
      if (n == r.read) continue;
      // A debug save that was loaded goes back to its own count.
      final from = n < r.read ? n : r.read;
      r.read = n;
      if (n - modMessages > from) {
        log('mod ${r.id}: ${n - modMessages - from} messages were lost');
      }
      if (item == null) continue;
      _apart(() {
        _each(item, from, n, (name, value) {
          _emitTo(r, 'message', [luaString(name), luaOfJson(value)]);
        });
      });
    }
  }

  /// Sends the message [name] with the JSON text [value] to the Lua of [r] in
  /// the game. Returns false when no session with the mod runs.
  bool send(ScriptRun r, String name, String value) {
    final s = _session;
    if (s == null || !r.plays) return false;
    s.post(UiEvent(modsScreen, r.id, 'message:$name', value));
    return true;
  }

  /// Counts the error [message] of [r]. The first ones go into the log.
  void failed(ScriptRun r, String message) {
    r.errors++;
    if (r.errors <= 20) log('mod ${r.id}: ScriptError: ${luaText(message)}');
    if (r.text.isNotEmpty) return;
    r.text = luaText(message);
    SessionModErrors.player(r.id, r.asErrors);
  }

  /// The game's `error` raises nothing and logs its text.
  void _logged(String channel, String message) {
    final r = _running;
    if (channel == 'ScriptError' && r != null) return failed(r, message);
    log('mod ${r?.id ?? ''}: ${luaText(message)}');
  }

  void _stop(ScriptRun r, String why) {
    r
      ..stopped = why
      ..handlers.clear();
    if (r.errors == 0) r.errors = 1;
    if (r.text.isEmpty) r.text = why;
    _release(r);
    ModActions.drop(r.id);
    screens.drop(r);
    log('mod ${r.id}: ${PlayerMods.playerFile} is stopped, $why');
    SessionModErrors.player(r.id, r.asErrors);
  }

  /// Keeps the count of errors, which a function of `frame` can raise at
  /// every frame.
  void _reportAll() {
    for (final r in _runs) {
      if (r.errors > 0) SessionModErrors.player(r.id, r.asErrors);
    }
  }

  /// Writes the values of `Player.Set` that wait.
  void flush() {
    for (final r in _runs) {
      r.store.flush();
    }
  }
}

final class _Host implements LuaHost {
  _Host(this._scripts);
  final PlayerScripts _scripts;
  final _clock = Stopwatch()..start();

  @override
  void write(String s) => _scripts._logged('print', s);
  @override
  void log(String channel, String message) =>
      _scripts._logged(channel, message);
  @override
  Uint8List? readResource(String name) => null;
  @override
  double clock() => _clock.elapsedMicroseconds / 1e6;
  @override
  int time() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
}
