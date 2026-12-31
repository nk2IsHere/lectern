// The scripts of the player's mods (docs/superpowers/specs, the design of
// the mods that players add). Each mod runs in the game's Lua state with
// globals of its own, a limit for its steps per tick and the `Mod` table.
import 'dart:convert';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mod_api.dart';
import 'mod_events.dart';
import 'mod_values.dart';
import 'prism_ui.dart';
import 'prism_ui_state.dart';

/// The screen of the UI model that tells the player about its mods. It is
/// never drawn as a screen of its own.
const modsScreen = 'player_mods';

/// The item of [modsScreen] with the state of the game that the player
/// scripts need. Its key `control` is true while the person has control.
const sessionItem = '#session';

/// The item of [modsScreen] with the last events of `Mod.On` for the player
/// scripts. Its keys are those of a mod's messages.
const eventsItem = '#events';

/// The item of [modsScreen] with the dialog nodes that ran in the episode. The
/// player asks for them with the action `ask` and the name of the save slot.
/// `n` counts the answers and `nodes` has the ids, 16 digits each.
const ranItem = '#ran';

/// The steps that a mod may take in one tick. The UI mod's own files take 202
/// at most. A million loop turns last about 65 ms.
const modSteps = 1000000;

/// The messages of a mod to its player script that the UI model keeps. The
/// player reads them once per frame.
const modMessages = 64;

/// A mod of the player in one session.
final class ModRun {
  ModRun(this.mod) : options = {...mod.options};

  final PlayerMod mod;
  String get id => mod.id;

  /// The values of the options, changed by the player's events in play.
  final Map<String, Object> options;

  /// The script errors of this session with the text of the first one.
  int errors = 0;
  String text = '';

  /// The reason that ended the mod for the session, or null while it runs.
  String? stopped;

  /// The count of messages that `Mod.Send` made in this session.
  int sent = 0;

  /// The values of `Mod.Set` as JSON texts by their keys.
  final kept = <String, String>{};

  /// The characters of [kept] with its keys.
  int keptSize = 0;

  // The members below are of the current Lua state.

  /// The functions of `Mod.EveryTick`.
  final ticks = <LuaFunction>[];

  /// The functions of `Mod.OnMessage`.
  final messages = <LuaFunction>[];

  /// The functions of `Mod.On` by the event.
  final events = <String, List<LuaFunction>>{};

  /// The entries of `Mod.PauseEntry`, each a label and the screen's name in
  /// the UI model.
  final pause = <(String, String)>[];

  /// The scripts whose hook ran and the files that `Mod.Require` ran, by
  /// lower-cased path.
  final applied = <String>{};

  /// The values that the files of `Mod.Require` returned.
  final required = <String, Object?>{};

  /// The prefix of the mod's screens in the UI model.
  late final prefix = '$id.';

  void reset() {
    ticks.clear();
    messages.clear();
    events.clear();
    pause.clear();
    applied.clear();
    required.clear();
  }
}

/// The tables of one mod in one Lua state.
final class ModTables {
  ModTables(this.prismUi, this.api, this.env, this.meter);
  final LuaTable prismUi, api, env;
  final LuaMeter meter;
}

/// The player's mods of a session, sim state that a snapshot holds.
final class ModScripts {
  ModScripts(this.ui, List<PlayerMod> mods, this.log)
    : runs = [for (final m in mods) ModRun(m)];

  final PrismUiState ui;
  final void Function(String) log;

  /// The mods, the lowest in the player's order first.
  final List<ModRun> runs;

  /// The player's choices and the game's notes.
  late final events = ModEvents(_publish);
  late final _players = runs.any(
    (r) => r.mod.ownFile(PlayerMods.playerFile) != null,
  );
  int _published = 0, _told = 0;

  final _tables = Expando<List<ModTables>>('mod tables');

  /// The meters of the current Lua state.
  LuaMeters? _meters;

  /// The tables of [run] in [ctx].
  ModTables tablesOf(LuaContext ctx, ModRun run) =>
      _tables[ctx]![runs.indexOf(run)];

  // alloc-setup: binds once per Lua state.
  /// Makes the mods' tables in [ctx], a new Lua state.
  void bind(LuaContext ctx) {
    final vm = ctx.vm;
    _noteStops();
    _meters = vm.meters
      ..defaultLimit = modSteps
      ..maxString = modMaxString;
    ui.model.open(modsScreen);
    events.watch(ctx.session);
    // alloc: once per Lua state
    _tables[ctx] = [for (final r in runs) _bindRun(ctx, r)];
  }

  // alloc-cold: once per mod and Lua state.
  ModTables _bindRun(LuaContext ctx, ModRun r) {
    r.reset();
    final vm = ctx.vm;
    final meter = vm.meters[r.id];
    if (r.stopped case final why?) meter.stop(why);
    _show(r);
    return ModTables(
      prismUiTable(ctx, ui, prefix: r.prefix),
      modTable(ctx, this, r),
      LuaTable()..metatable = (LuaTable()..set('__index', vm.globals)),
      meter,
    );
  }

  // alloc-cold: once per Lua state.
  /// Runs each mod's `init.lua`.
  void booted(LuaContext ctx) {
    for (final r in runs) {
      runFile(ctx, null, r, 'init.lua');
    }
  }

  // alloc-cold: a script's load.
  /// Runs each mod's file of the shipped script [name] once in this Lua
  /// state, the lowest mod first.
  void scriptRan(LuaContext ctx, LuaThread? L, String name) {
    final file = name.replaceAll('\\', '/').split('/').last;
    final dot = file.lastIndexOf('.');
    final stem = dot < 0 ? file : file.substring(0, dot);
    for (final r in runs) {
      runFile(ctx, L, r, 'scripts/$stem.lua');
    }
  }

  // alloc-cold: a script's load.
  /// Runs the file [rel] of [r] once in this Lua state on thread [L], or on
  /// the main thread. A missing file is no error. Returns the value that the
  /// file returned.
  Object? runFile(LuaContext ctx, LuaThread? L, ModRun r, String rel) {
    if (r.stopped != null) return null;
    final f = r.mod.file(ctx.session.slice.root, rel);
    if (f == null || !r.applied.add(rel.toLowerCase())) return null;
    return ctx.session.extensions.apart(() {
      final t = tablesOf(ctx, r);
      final LuaFunction chunk;
      try {
        // A chunk name after `=` is kept from its start when it is long, and
        // the mod's id stays in the text of an error.
        chunk = ctx.vm.load(
          f.readAsBytesSync(),
          '=${r.id}/$rel',
          env: t.env,
          meter: t.meter,
        );
      } on LuaLoadError catch (e) {
        ctx.session.log('ScriptError: ${e.message}');
        return null;
      }
      return protected(ctx, L, chunk, [t.prismUi, t.api]);
    });
  }

  // alloc-cold: a mod's file or callback.
  /// Calls [f] of a mod with [args] on thread [L], or on the main thread. An
  /// error is logged and ends the call alone. Returns the first result.
  Object? protected(
    LuaContext ctx,
    LuaThread? L,
    LuaFunction f,
    List<Object?> args,
  ) {
    if (L == null) {
      final out = ctx.sm.pcallMain(f, args);
      return out.isEmpty ? null : out.first;
    }
    final top = L.getTop();
    L.push(f);
    for (final a in args) {
      L.push(a);
    }
    Object? out;
    if (L.pcall(args.length, 1, 0) == luaOk) {
      out = L.arg(-1);
    } else {
      ctx.session.log('ScriptError: ${L.toStr(-1) ?? 'an error'}');
    }
    L.setTop(top);
    return out;
  }

  /// Gives each mod its steps for the tick.
  void tickStarted(GameSession s) {
    _meters = s.lua.vm.meters;
    _noteStops();
    for (var i = 0; i < runs.length; i++) {
      _meters![runs[i].id].refill();
    }
  }

  /// A mod moves the drawn camera, which the player keeps from doing while
  /// the person has control.
  late final _camera = runs.any((r) => r.mod.player.contains('camera'));

  /// Calls the functions of `Mod.EveryTick`.
  void everyTick(GameSession s) {
    if (_camera) {
      ui.model.set(modsScreen, sessionItem, 'control', s.playerHasControl);
    }
    for (var i = 0; i < runs.length; i++) {
      final r = runs[i];
      for (var k = 0; k < r.ticks.length && r.stopped == null; k++) {
        final f = r.ticks[k];
        // alloc: a mod's callback
        s.extensions.apart(() => s.lua.sm.pcallMain(f, const []));
      }
    }
    _noteStops();
  }

  /// Gives the events since the last tick to the functions of `Mod.On`, each
  /// on a script thread of its own.
  void deliverEvents(GameSession s) {
    if (events.pending.isEmpty) return;
    _deliverEvents(s);
  }

  // alloc-cold: only on a tick with an event.
  void _deliverEvents(GameSession s) {
    final all = [...events.pending];
    events.pending.clear();
    for (final (event, value) in all) {
      for (final r in runs) {
        final fns = r.events[event];
        // A function may add another one.
        for (var i = 0; fns != null && i < fns.length; i++) {
          if (r.stopped != null) break;
          s.extensions.apart(() => s.lua.sm.start(fns[i], [luaOfJson(value)]));
        }
      }
    }
    _noteStops();
  }

  // alloc-cold: an event of the game.
  void _publish(ModEvent e) {
    if (!_players) return;
    _ring(eventsItem, ++_published, e.$1, e.$2);
  }

  // alloc-cold: a value that a mod keeps.
  /// Sets the value [key] of [r] to the JSON value [value]. Null removes it.
  /// Returns false and changes nothing when the values would be over
  /// [modMaxKept].
  bool keep(ModRun r, String key, Object? value) {
    int size(String? text) => text == null ? 0 : key.length + text.length;
    final text = value == null ? null : jsonEncode(value);
    final now = r.keptSize - size(r.kept[key]) + size(text);
    if (text != null && now > modMaxKept) return false;
    text == null ? r.kept.remove(key) : r.kept[key] = text;
    r.keptSize = now;
    return true;
  }

  // alloc-cold: only on a tick with UI input.
  /// Takes the event [e] when it is for a mod. Returns false for an event of
  /// another screen.
  bool deliver(GameSession s, UiEvent e) {
    if (e.screen == modsScreen) {
      final hash = e.item.indexOf('#pause');
      if (hash >= 0) {
        final r = _run(e.item.substring(0, hash));
        final n = int.tryParse(e.item.substring(hash + 6));
        if (r != null && n != null && n >= 0 && n < r.pause.length) {
          _open(s, r, r.pause[n].$2);
        }
      } else if (e.item == ranItem) {
        _tellRan(s, '${e.value}');
      } else if (e.action.startsWith('option:')) {
        final name = e.action.substring(7);
        final r = _run(e.item);
        final v = e.value;
        if (r != null && v != null && r.options.containsKey(name)) {
          r.options[name] = v;
        }
      } else if (e.action.startsWith('message:')) {
        _message(s, _run(e.item), e.action.substring(8), e.value);
      }
      return true;
    }
    final dot = e.screen.indexOf('.');
    final r = dot < 0 ? null : _run(e.screen.substring(0, dot));
    if (r == null) return false;
    if (e.action == 'close' && e.item.isEmpty) ui.model.close(e.screen);
    _input(s, r, e);
    return true;
  }

  // alloc-cold: when a chart opens.
  /// Shows the nodes of the event log of [slot], which the game writes to its
  /// file only as it saves.
  void _tellRan(GameSession s, String slot) {
    final log = s.events.store('_${slot}_id.estore');
    ui.model
      ..set(modsScreen, ranItem, 'n', (++_told).toDouble())
      ..set(
        modsScreen,
        ranItem,
        'nodes',
        log == null ? '' : episodeNodes(log).map(hex64).join(),
      );
  }

  void _open(GameSession s, ModRun r, String screen) {
    if (r.stopped != null) return;
    ui.model.open(screen);
    _input(s, r, UiEvent(screen, '', 'open'));
  }

  /// Gives [e] to the function of `PrismUI.OnInput` for its screen, on a
  /// script thread of its own.
  void _input(GameSession s, ModRun r, UiEvent e) {
    final f = ui.inputs[e.screen];
    if (f == null || r.stopped != null) return;
    final v = e.value;
    s.extensions.apart(
      () => s.lua.sm.start(f, [
        luaString(e.item),
        luaString(e.action),
        v is String ? luaString(v) : v,
      ]),
    );
  }

  // alloc-cold: a message of a mod.
  /// Gives the message [name] of the player script of [r] to the functions
  /// of `Mod.OnMessage`, each on a script thread of its own. [value] is a
  /// JSON text.
  void _message(GameSession s, ModRun? r, String name, Object? value) {
    if (r == null || r.stopped != null || value is! String) return;
    final json = jsonDecode(value);
    for (final f in r.messages) {
      s.extensions.apart(
        () => s.lua.sm.start(f, [luaString(name), luaOfJson(json)]),
      );
    }
  }

  // alloc-cold: a message of a mod.
  /// Puts the message [name] of [r] with the Lua value [v] into the UI
  /// model, where the player reads it for the mod's player script. The item
  /// `<id>#out` has the count of messages as `n` and the last [modMessages]
  /// of them as the JSON texts `m0`, `m1` and so on.
  void send(LuaThread L, ModRun r, String name, Object? v) {
    final value = jsonOfLua(L, v, 'Mod.Send');
    if (jsonEncode([name, value]).length > modMaxMessage) {
      L.luaError('Mod.Send: a message is larger than 64 KB');
    }
    _ring('${r.id}#out', ++r.sent, name, value);
  }

  // alloc-cold: a message of a mod.
  void _ring(String item, int n, String name, Object? value) => ui.model
    ..set(modsScreen, item, 'm${n % modMessages}', jsonEncode([n, name, value]))
    ..set(modsScreen, item, 'n', n.toDouble());

  ModRun? _run(String id) {
    for (final r in runs) {
      if (r.id == id) return r;
    }
    return null;
  }

  // alloc-cold: a script's error.
  /// Counts the script error [message] for the mod whose file raised it. A
  /// chunk name starts an error's text (`<id>/<file>:<line>:`).
  void scriptError(String message) {
    const head = 'ScriptError: ';
    if (!message.startsWith(head)) return;
    final slash = message.indexOf('/', head.length);
    if (slash < 0) return;
    final r = _run(message.substring(head.length, slash));
    if (r == null) return;
    r.errors++;
    if (r.text.isEmpty) r.text = luaText(message.substring(head.length));
    _show(r);
  }

  /// Ends the mods whose steps ran out since the last call. Their screens
  /// close.
  void _noteStops() {
    final meters = _meters;
    if (meters == null) return;
    for (var i = 0; i < runs.length; i++) {
      final r = runs[i];
      if (r.stopped != null) continue;
      final why = meters[r.id].reason;
      if (why != null) _stop(r, why);
    }
  }

  // alloc-cold: a mod's end.
  void _stop(ModRun r, String why) {
    r
      ..stopped = why
      ..ticks.clear()
      ..messages.clear()
      ..events.clear()
      ..pause.clear();
    if (r.text.isEmpty) r.text = why;
    if (r.errors == 0) r.errors = 1;
    for (final name in [...ui.model.screens.keys]) {
      if (name.startsWith(r.prefix)) ui.model.close(name);
    }
    ui.bindings.removeWhere((b) => b.screen.startsWith(r.prefix));
    log('mod ${r.id}: stopped, $why');
    showPause(r);
    _show(r);
  }

  // alloc-cold: a mod's error or a new Lua state.
  /// Puts the errors of [r] into the UI model.
  void _show(ModRun r) {
    if (r.errors == 0) return;
    ui.model
      ..set(modsScreen, r.id, 'errors', r.errors.toDouble())
      ..set(modsScreen, r.id, 'text', r.text)
      ..set(modsScreen, r.id, 'stopped', r.stopped != null);
  }

  // alloc-cold: when a mod adds an entry.
  /// Puts the pause entries of [r] into the UI model. An entry that is gone
  /// has no label.
  void showPause(ModRun r) {
    final had = ui.model.screens[modsScreen]?.items ?? const {};
    for (var i = 0; i < r.pause.length; i++) {
      ui.model
        ..set(modsScreen, '${r.id}#pause$i', 'label', r.pause[i].$1)
        ..set(modsScreen, '${r.id}#pause$i', 'screen', r.pause[i].$2);
    }
    for (var i = r.pause.length; had['${r.id}#pause$i'] != null; i++) {
      ui.model.set(modsScreen, '${r.id}#pause$i', 'label', null);
    }
  }

  // alloc-cold: once per snapshot.
  /// The mods with their versions and files, which a snapshot depends on.
  /// The number at the start is the form of [snapWrite].
  String get key => [
    for (final r in runs)
      '3 ${r.id} ${r.mod.version} ${PlayerMods.hashOf(r.mod)}',
  ].join(', ');

  // alloc-cold: once per recording.
  /// The mods as a route's header gives them.
  List<Map<String, Object?>> toHeader() => [
    for (final r in runs)
      {
        'id': r.id,
        'version': r.mod.version,
        'hash': PlayerMods.hashOf(r.mod),
        // A checkout can have the mod without its built program.
        if (r.mod.programHash.length > 16)
          'program': r.mod.programHash.substring(0, 16),
        'options': {...r.options},
      },
  ];

  // alloc-cold: once per replay.
  /// Takes the options that a route was recorded with. Mods other than the
  /// route's are logged, and the replay may then leave the recorded run.
  void routeStarted(Object? mods) {
    final theirs = {
      for (final m in mods is List ? mods : const [])
        if (m is Map) '${m['id']} ${m['hash']}': m,
    };
    final ours = {
      for (final r in runs) '${r.id} ${PlayerMods.hashOf(r.mod)}': r,
    };
    for (final MapEntry(:key, value: r) in ours.entries) {
      final m = theirs[key];
      if (m == null) {
        log('the route was recorded without this mod: $key');
      } else if (m['options'] case final Map o) {
        for (final MapEntry(key: name, :value) in o.entries) {
          if (r.options.containsKey(name) && value is Object) {
            r.options['$name'] = value is num ? value.toDouble() : value;
          }
        }
      }
    }
    for (final k in theirs.keys) {
      if (!ours.containsKey(k)) log('the route was recorded with the mod $k');
    }
  }

  void snapWrite(SnapWriter w) {
    events.snapWrite(w);
    w.uint(_published);
    for (final r in runs) {
      w
        ..map(r.options, w.str, w.value)
        ..uint(r.errors)
        ..str(r.text)
        ..boolean(r.stopped != null)
        ..str(r.stopped ?? '')
        ..uint(r.sent)
        ..map(r.kept, w.str, w.str)
        ..map(r.events, w.str, (List<LuaFunction> l) => w.list(l, w.ref))
        ..list(r.ticks, w.ref)
        ..list(r.messages, w.ref)
        ..list(r.pause, (p) {
          w
            ..str(p.$1)
            ..str(p.$2);
        })
        ..strs(r.applied)
        ..map(r.required, w.str, w.value);
    }
  }

  void snapRead(SnapReader r) {
    events.snapRead(r);
    _published = r.uint();
    for (final m in runs) {
      r.mapInto(m.options, r.str, () => r.value()!);
      m
        ..errors = r.uint()
        ..text = r.str();
      final stopped = r.boolean();
      final why = r.str();
      m
        ..stopped = stopped ? why : null
        ..sent = r.uint();
      r.mapInto(m.kept, r.str, r.str);
      m.keptSize = m.kept.entries.fold(
        0,
        (n, e) => n + e.key.length + e.value.length,
      );
      r.mapInto(m.events, r.str, () => r.list(r.ref<LuaFunction>));
      m.ticks
        ..clear()
        ..addAll(r.list(r.ref<LuaFunction>));
      m.messages
        ..clear()
        ..addAll(r.list(r.ref<LuaFunction>));
      m.pause
        ..clear()
        ..addAll(r.list(() => (r.str(), r.str())));
      m.applied
        ..clear()
        ..addAll(r.strs());
      r.mapInto(m.required, r.str, r.value);
    }
  }
}

/// Registers the codec of the mods' state.
void registerModSnap(SnapRegistry reg) => reg.codec<ModScripts>(
  'ui.ModScripts',
  write: (w, s) => s.snapWrite(w),
  read: (r, s) => s.snapRead(r),
);
