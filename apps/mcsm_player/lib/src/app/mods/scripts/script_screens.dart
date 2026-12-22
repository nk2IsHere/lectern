// The screens of the player scripts, in the main menu, over the game and in
// the place of Lectern's own.
import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:mcsm_lua/mcsm_lua.dart' show LuaFunction;
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMods;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'player_scripts.dart';

/// A row of the main menu or the pause menu that opens the screen [screen],
/// its name in the UI model.
typedef ScriptEntry = ({ScriptRun run, String label, String screen});

/// The name of `Player.Replace` for the pause menu, which the player draws
/// itself.
const pauseReplaceable = 'menu';

/// The data of a stand-in, with the state of the game's screen that it was
/// read from.
final class _Feed {
  _Feed(this.name, this.screen);

  /// The name of `Player.Replace` and the mod's screen in the UI model.
  final String name, screen;
  UiScreen? _from;
  int _version = -1;

  /// The values that the facts gave, by the number of the read that gave them
  /// last.
  final _given = <String, Map<String, int>>{};
  int _read = 0;
}

/// The screens that the player scripts open and fill. Their data is a UI
/// model of its own on the UI isolate, apart from the game's.
final class ScriptScreens extends ChangeNotifier {
  ScriptScreens(this._call, this._failed);

  /// Calls a function of a script with the item, the action and the value of
  /// an event.
  final void Function(ScriptRun r, LuaFunction f, UiEvent e) _call;
  final void Function(ScriptRun r, String message) _failed;

  final model = UiModel();
  final ui = UiReplica();

  /// The screens of the game that a mod's screen stands in for.
  final standIns = UiStandIns();

  /// The rows of the main menu, those of the highest mod first.
  final entries = <ScriptEntry>[];

  /// The rows of the pause menu in the same order.
  final pauseEntries = <ScriptEntry>[];

  /// The open screens, the one opened last at the end.
  final open = <String>[];

  /// The screens of the mods for the main menu.
  ModScreens menuScreens = ModScreens();

  final _owners = <String, ScriptRun>{};
  final _inputs = <String, LuaFunction>{};

  /// The screens that stand in, by the name of `Player.Replace` and the id of
  /// the mod.
  final _replaces = <String, Map<String, String>>{};
  final _feeds = <String, _Feed>{};
  int _loads = 0;
  bool _changed = false, _telling = false;

  /// The most rows of a mod in each of the two menus, and the most characters
  /// of one.
  static const mostEntries = 2, maxLabel = 24;

  /// Forgets everything for scripts that start anew.
  void reset() {
    entries.clear();
    pauseEntries.clear();
    _owners.clear();
    _inputs.clear();
    _replaces.clear();
    _changed = true;
    closeAll();
    model.clear();
    settle();
  }

  /// Closes every screen, as the main menu shows or an episode opens. Their
  /// data stays.
  void closeAll() {
    open.toList().forEach(close);
    _feeds.values.toList().forEach(_endFeed);
    settle();
  }

  /// Forgets what the stopped script [r] shows.
  void drop(ScriptRun r) {
    entries.removeWhere((e) => identical(e.run, r));
    pauseEntries.removeWhere((e) => identical(e.run, r));
    for (final m in _replaces.values) {
      m.remove(r.id);
    }
    for (final MapEntry(key: name, value: o) in _owners.entries) {
      if (identical(o, r)) {
        _inputs.remove(name);
        close(name);
      }
    }
    _changed = true;
  }

  /// Reads the screens of [runs] for the main menu. The screens before them
  /// go with their pictures once nothing draws them.
  // alloc-cold: when the mods change.
  Future<void> load(List<ScriptRun> runs) async {
    final load = ++_loads;
    menuScreens = ModScreens();
    final of = {
      for (final r in runs)
        if (r.mod.player.contains('menus')) r.id: r,
    };
    if (of.isEmpty) return;
    final read = await ModScreens.load([
      for (final r in of.values)
        ModFiles(r.id, file: r.mod.ownFile, list: r.mod.ownList),
    ]);
    if (load != _loads) return;
    void failed(String mod, String screen, String reason) {
      if (of[mod] case final r?) {
        _failed(r, 'screens/$screen.rfwtxt: $reason');
      }
      close('$mod.$screen');
      settle();
    }

    for (final MapEntry(key: name, value: reason) in read.problems.entries) {
      final dot = name.indexOf('.');
      failed(name.substring(0, dot), name.substring(dot + 1), reason);
    }
    menuScreens = read..onProblem = failed;
    _changed = true;
    settle();
  }

  /// The name in the UI model of the screen [screen] of [r], or null when the
  /// mod has no such file.
  String? nameOf(ScriptRun r, String screen) {
    final name = '${r.id}.$screen';
    if (_owners.containsKey(name)) return name;
    if (r.mod.ownFile('screens/$screen.rfwtxt') == null) return null;
    _owners[name] = r;
    return name;
  }

  void show(String name) {
    if (model.isOpen(name)) return;
    model.open(name);
    open.add(name);
    _changed = true;
  }

  void close(String name) {
    if (!model.isOpen(name)) return;
    model.close(name);
    open.remove(name);
    _changed = true;
  }

  void onInput(String name, LuaFunction? f) =>
      f == null ? _inputs.remove(name) : _inputs[name] = f;

  /// Adds or changes the row of [entries] or, with [pause], of [pauseEntries]
  /// that opens the screen [name]. Returns false for a row too many.
  bool addEntry(ScriptRun r, String label, String name, {bool pause = false}) {
    final entries = pause ? pauseEntries : this.entries;
    final e = (run: r, label: label, screen: name);
    final at = entries.indexWhere((o) => o.screen == name);
    if (at >= 0) {
      entries[at] = e;
    } else {
      if (entries.where((o) => identical(o.run, r)).length >= mostEntries) {
        return false;
      }
      // The scripts start with the lowest mod.
      final first = entries.indexWhere((o) => !identical(o.run, r));
      final own = entries.lastIndexWhere((o) => identical(o.run, r));
      entries.insert(
        own >= 0
            ? own + 1
            : first < 0
            ? 0
            : first,
        e,
      );
    }
    _changed = true;
    return true;
  }

  /// Draws the screen [name] of [r] in the place of Lectern's [what], or no
  /// longer with null.
  void replace(ScriptRun r, String what, String? name) {
    final m = _replaces[what] ??= {};
    name == null ? m.remove(r.id) : m[r.id] = name;
  }

  /// The mod that draws a screen that [mod] replaces too, with the screen's
  /// name, or null. [order] has the mods, the highest first.
  (String, String)? coveredBy(String mod, Iterable<String> order) {
    for (final MapEntry(key: what, value: m) in _replaces.entries) {
      if (!m.containsKey(mod)) continue;
      final first = order.where(m.containsKey).firstOrNull;
      if (first != null && first != mod) return (first, what);
    }
    return null;
  }

  /// The screen that stands in for [what] in [s]: that of the highest mod
  /// whose screen draws.
  String? _standIn(String what, ScriptSession s, List<ScriptRun> runs) {
    final m = _replaces[what];
    if (m == null || m.isEmpty) return null;
    for (var i = runs.length - 1; i >= 0; i--) {
      final r = runs[i];
      if (!r.plays || r.stopped != null) continue;
      final name = m[r.id];
      final screen = name == null ? null : s.screens.screens[name];
      if (screen != null && screen.problem == null) return name;
    }
    return null;
  }

  /// The screen that draws the pause menu, or null for Lectern's own.
  String? get pauseScreen => _feeds[pauseReplaceable]?.screen;

  /// Gives the stand-ins what the game's screens show in this frame.
  void feed(ScriptSession s, List<ScriptRun> runs) {
    if (_replaces.isEmpty) return;
    for (final what in _replaces.keys) {
      final name = _standIn(what, s, runs);
      var f = _feeds[what];
      if (f?.screen != name) {
        if (f != null) _endFeed(f);
        f = name == null ? null : _feeds[what] = _Feed(what, name);
        if (f != null) {
          UiReplaceables.all[what]?.models.forEach(standIns.add);
        }
      }
      if (f != null && what != pauseReplaceable) _facts(f, s);
    }
    settle();
  }

  void _endFeed(_Feed f) {
    _feeds.remove(f.name);
    UiReplaceables.all[f.name]?.models.forEach(standIns.remove);
    _read(f, (_) => false);
  }

  void _facts(_Feed f, ScriptSession s) {
    final what = UiReplaceables.all[f.name]!;
    UiScreen? from;
    for (var i = 0; i < what.models.length && from == null; i++) {
      final screen = _of(s, what.models[i]);
      if (screen != null && screen.open) from = screen;
    }
    if (identical(from, f._from) && (from?.version ?? -1) == f._version) {
      return;
    }
    f
      .._from = from
      .._version = from?.version ?? -1;
    final screen = from;
    _read(
      f,
      screen == null
          ? (_) => false
          // alloc: only on a frame that changed the screen
          : (set) => what.facts(UiScreenContext(screen, (_) {}), set),
    );
  }

  static UiScreen? _of(ScriptSession s, String model) {
    for (final (_, ui) in s.uis) {
      if (ui.screens[model] case final screen?) return screen;
    }
    return null;
  }

  /// Puts the values that [facts] gives into the screen of [f], takes back
  /// those of the read before that it does not give, and shows the screen
  /// while it returns true.
  void _read(_Feed f, bool Function(UiFactSink set) facts) {
    final read = ++f._read;
    final shows = facts((item, key, value) {
      (f._given[item] ??= {})[key] = read;
      model.set(f.screen, item, key, value);
    });
    for (final MapEntry(key: item, value: keys) in f._given.entries) {
      for (final MapEntry(:key, value: last) in keys.entries) {
        if (last == read || last < 0) continue;
        keys[key] = -1;
        model.set(f.screen, item, key, null);
      }
    }
    shows ? model.open(f.screen) : model.close(f.screen);
  }

  /// Gives the pause menu's stand-in the menu's [title] and its [entries], or
  /// hides it with null.
  void feedPause(String title, List<String>? entries) {
    final f = _feeds[pauseReplaceable];
    if (f == null) return;
    _read(f, (set) {
      if (entries == null) return false;
      set('menu', 'title', title);
      for (var i = 0; i < entries.length; i++) {
        set('entries#${i + 1}', 'label', entries[i]);
        set('entries#${i + 1}', 'number', i + 1.0);
      }
      return true;
    });
    settle();
  }

  /// Takes the event [e] of a screen that the scripts own.
  void post(UiEvent e, {ScriptSession? session}) {
    if (session != null) _press(e, session);
    if (e.action == 'close' && e.item.isEmpty) close(e.screen);
    final r = _owners[e.screen], f = _inputs[e.screen];
    if (r != null && f != null) _call(r, f, e);
    settle();
  }

  /// Presses the game's hidden control that [e] of a stand-in stands for.
  void _press(UiEvent e, ScriptSession s) {
    for (final f in _feeds.values) {
      if (f.screen != e.screen) continue;
      final press = UiReplaceables.all[f.name]?.press;
      final from = f._from;
      if (press == null || from == null) return;
      final at = press(UiScreenContext(from, (_) {}), e.item, e.action);
      if (at != null) s.controls.click(at);
      return;
    }
  }

  /// Opens the screen of the row [e], which [screens] draws, by default those
  /// of the main menu. Returns false for a screen that cannot be drawn.
  bool pick(ScriptEntry e, {ModScreens? screens}) {
    final s = (screens ?? menuScreens).screens[e.screen];
    if (s == null || s.problem != null) return false;
    show(e.screen);
    post(UiEvent(e.screen, '', 'open'));
    return true;
  }

  /// Makes the changes of the model visible and tells the main menu about
  /// them. The listeners build widgets and are called after the running code.
  void settle() {
    if (model.takeDelta() case final d?) ui.apply(d);
    if (!_changed || _telling) return;
    _telling = true;
    scheduleMicrotask(() {
      _telling = _changed = false;
      notifyListeners();
    });
  }

  /// Raises an error message for a wrong name of `Player.Replace`.
  static String? problemOf(String what) =>
      what == pauseReplaceable || UiReplaceables.all.containsKey(what)
      ? null
      : "there is no screen '$what'. The screens are "
            '${[...UiReplaceables.all.keys, pauseReplaceable].join(', ')}';

  /// The mods' order of the Mods page, the highest first.
  static Iterable<String> get order => [
    for (final m in PlayerMods.all())
      if (m.on) m.id,
  ];
}
