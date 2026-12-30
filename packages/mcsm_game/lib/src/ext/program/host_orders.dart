// The orders of a mod, which the game carries out in their order.
import 'dart:convert';
import 'dart:typed_data';

import 'package:lectern_mod/host.dart';
import 'package:mcsm_chore/mcsm_chore.dart' as chore;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../../input/cursor_travel.dart';
import '../../lua/objects.dart' show symbolOfLua;
import '../../scenes/scenes.dart';
import '../../session/session.dart';
import 'agent_looks.dart';
import 'host_rows.dart';
import 'kept_places.dart';

/// The bone groups of the parts of a body. The clip of a part neither lifts nor
/// turns the body.
const _parts = [
  {'AG_BodyUpper': 1.0},
  {'AG_BodyUpper': 1.0, 'AG_BodyLower': 1.0},
];

typedef _PartChore = ({chore.Controller controller, String agent, int part});

final class HostOrders {
  HostOrders(this.session, this.rows, this.log) : kept = KeptPlaces(session);
  final GameSession session;
  final HostRows rows;
  final ModLog log;
  final KeptPlaces kept;

  /// The texts by the mod's numbers, and the keys of those that are properties.
  final _texts = <String>[];
  final _keys = <int>[];

  /// The sounds of this frame with their volumes, and what the player hears of
  /// everything.
  final sounds = <(String, double)>[];
  double loudness = 1;

  /// The changes of the mod's screen since the last take.
  Uint8List? screen;

  /// The way of the mouse while the mod holds the pointer.
  final travel = CursorTravel();
  bool holdsPointer = false;

  /// The agent in whose paused scene the pointer is free, or null.
  GameAgent? _pointerOf;

  /// Takes the way of the mouse in this frame.
  void takeTravel() {
    if (!holdsPointer) return;
    if (_pointerOf case final a?) {
      if (!a.alive || !(session.dt * a.scene.timeScale > 0)) return;
    }
    travel.take(session);
  }

  /// The chores that play on a part of a body.
  final _onParts = <_PartChore>[];

  /// The values that the mod set on agents, to give them back when it ends.
  final _set = <GameAgent, Set<int>>{};

  // alloc-cold: the first use of a text
  void _text(Block orders, int at) {
    _texts.add(_textAt(orders, at));
    _keys.add(0);
  }

  // alloc-cold: a text in an order
  static String _textAt(Block orders, int at) => utf8.decode(
    Uint8List.sublistView(
      orders.bytes,
      (at + 1) << 3,
      ((at + 1) << 3) + orders.ints[at],
    ),
  );

  int _key(int text) {
    final had = _keys[text];
    return had != 0 ? had : _keys[text] = symbolOfLua(_texts[text]);
  }

  /// Carries out the orders and the changes of rows since the last call.
  void apply() {
    final orders = rows.memory.orders, end = orders.used >> 3;
    // An order that starts something of the game does not see itself again.
    orders.used = 0;
    var at = 0;
    while (at < end) {
      final which = GameOrder.values[orders.ints[at]];
      _apply(which, orders, at + 2);
      at += 2 + orders.ints[at + 1];
    }
    rows.applyChanges();
  }

  void _apply(GameOrder which, Block orders, int at) {
    final i = orders.ints, f = orders.floats;
    switch (which) {
      case GameOrder.text:
        _text(orders, at);
      case GameOrder.place || GameOrder.placeLocal:
        final a = rows.agents[i[at]];
        if (!a.alive) return;
        which == GameOrder.place
            ? a.placeWorld(
                f[at + 1],
                f[at + 2],
                f[at + 3],
                f[at + 4],
                f[at + 5],
                f[at + 6],
                f[at + 7],
              )
            : a.placeLocal(
                f[at + 1],
                f[at + 2],
                f[at + 3],
                f[at + 4],
                f[at + 5],
                f[at + 6],
                f[at + 7],
              );
      case GameOrder.setNumber:
        // alloc: a number that changed
        _put(i[at], i[at + 1], 'float', f[at + 2]);
      case GameOrder.setFlag:
        _put(i[at], i[at + 1], 'bool', i[at + 2] != 0);
      case GameOrder.setText:
        _put(i[at], i[at + 1], 'string', _texts[i[at + 2]]);
      case GameOrder.setColour:
        // alloc: a colour that changed
        _put(i[at], i[at + 1], 'Color', [
          f[at + 2],
          f[at + 3],
          f[at + 4],
          f[at + 5],
        ]);
      case GameOrder.setVector:
        // alloc: a vector that changed
        _put(i[at], i[at + 1], 'Vector3', [f[at + 2], f[at + 3], f[at + 4]]);
      case GameOrder.clear:
        final a = rows.agents[i[at]], key = _key(i[at + 1]);
        _set[a]?.remove(key);
        if (!a.alive) return;
        session.runtime.agentTransientSet(a.name, entry: a.data).remove(key);
      case GameOrder.give:
        final a = rows.agents[i[at]];
        if (!a.alive) return;
        // alloc: a value that changed
        final value = i[at + 2] == valueIsFlag ? f[at + 3] != 0 : f[at + 3];
        session.propsOf(a).set(_key(i[at + 1]), value);
      case GameOrder.show:
        showAgent(session, rows.agents[i[at]], i[at + 1] != 0);
      case GameOrder.vanish:
        vanishAgent(session, rows.agents[i[at]], on: i[at + 1] != 0);
      case GameOrder.fade:
        final a = rows.agents[i[at]];
        if (a.alive) fadeAgent(session, a, f[at + 1]);
      case GameOrder.lightLike:
        lightAgentLike(session, rows.agents[i[at]], rows.agents[i[at + 1]]);
      case GameOrder.bakedLight:
        final a = rows.agents[i[at]];
        i[at + 1] == 0
            ? takeBakedLight(session, a)
            : bakeLightOn(session, a, f[at + 2], f[at + 3], f[at + 4]);
      case GameOrder.keepPlace:
        kept.keep(rows.agents[i[at]].name, i[at + 1] != 0);
      case GameOrder.fadeTo ||
          GameOrder.fadeOut ||
          GameOrder.loops ||
          GameOrder.end ||
          GameOrder.letGo:
        _endOf(which, i[at], i[at + 1], f[at + 2], f[at + 3]);
      case GameOrder.onPart:
        if (rows.at(i[at], i[at + 1]) case final c?) {
          _onPart(c, rows.agents[i[at + 2]].name, i[at + 3]);
        }
      case GameOrder.sound:
        // alloc: a sound that starts
        sounds.add((_texts[i[at]], f[at + 1]));
      case GameOrder.loudness:
        loudness = f[at];
      case GameOrder.screen:
        final from = (at + 1) << 3;
        // alloc: a screen that changed, which the frame message keeps
        screen = orders.bytes.sublist(from, from + i[at]);
      case GameOrder.holdPointer:
        final on = i[at] != 0;
        if (holdsPointer && !on) travel.release(session);
        holdsPointer = on;
        _pointerOf = i[at + 1] < 0 ? null : rows.agents[i[at + 1]];
      case GameOrder.movesCamera:
        _movesCamera(i[at] != 0);
      case GameOrder.joinLights:
        joinLightsOf(session, rows.agents[i[at]], rows.agents[i[at + 1]]);
      case GameOrder.log:
        log.add(_textAt(orders, at));
    }
  }

  void _movesCamera(bool on) => session.render.ownCamera = on;

  void _put(int id, int text, String type, Object value) {
    final a = rows.agents[id], key = _key(text);
    if (!a.alive) return;
    // alloc: the first value that the mod sets on an agent
    (_set[a] ??= {}).add(key);
    session.runtime
        .agentTransientSet(a.name, entry: a.data)
        .setLocal(key, type, value);
  }

  void _endOf(GameOrder which, int row, int use, double a, double b) {
    final c = rows.at(row, use);
    if (c == null) return;
    // A fade begins at the weight that the mod set before it.
    rows.applyPlaying(row);
    switch (which) {
      case GameOrder.fadeTo:
        c.fadeTo(a, b);
      case GameOrder.fadeOut:
        c.fadeOut(a);
      case GameOrder.end:
        c.kill();
      case GameOrder.loops:
        c.looping = a != 0;
      default:
        letGo(session, c, a);
    }
    rows.readPlaying(row);
  }

  // alloc-cold: once per swing, attack and hit
  void _onPart(chore.Controller c, String agent, int part) {
    _onParts
      ..removeWhere((p) => p.controller.finished)
      ..add((controller: c, agent: agent, part: part));
    _setPart(_onParts.last);
  }

  void _setPart(_PartChore p) {
    for (final i in session.runtime.engine.playing) {
      if (!identical(i.controller, p.controller)) continue;
      // The weapon is an agent of the chore too, and its grip is a mover.
      i
        ..part = chore.BodyPart(p.agent, _parts[p.part])
        ..staysPut = (a) => a == p.agent;
    }
  }

  // alloc-cold: a mod that was ended
  /// Gives back what the mod holds, for one that cannot do it itself.
  void giveBack() {
    apply();
    for (final c in rows.playing) {
      if (c == null || c.finished) continue;
      c.manualTime ? letGo(session, c, 0.15) : c.fadeOut(0.15);
    }
    for (final MapEntry(key: a, value: keys) in _set.entries) {
      if (!a.alive) continue;
      keys.forEach(
        session.runtime.agentTransientSet(a.name, entry: a.data).remove,
      );
    }
    _set.clear();
    kept.clear();
    if (holdsPointer) travel.release(session);
    holdsPointer = false;
    _movesCamera(false);
    loudness = 1;
    sounds.clear();
  }

  // The snapshot. The texts are the mod's, which gives them anew.

  void snapWrite(SnapWriter w) {
    w
      ..f64(loudness)
      ..boolean(holdsPointer)
      ..ref(_pointerOf)
      ..boolean(session.render.ownCamera)
      ..strs(kept.names)
      ..list(_onParts, (p) {
        w
          ..ref(p.controller)
          ..str(p.agent)
          ..uint(p.part);
      })
      ..uint(_set.length);
    for (final MapEntry(:key, :value) in _set.entries) {
      w
        ..ref(key)
        ..ints([...value]);
    }
    travel.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    loudness = r.f64();
    holdsPointer = r.boolean();
    _pointerOf = r.ref<GameAgent?>();
    _movesCamera(r.boolean());
    _names = r.strs();
    r.listInto(
      _onParts,
      () => (
        controller: r.ref<chore.Controller>(),
        agent: r.str(),
        part: r.uint(),
      ),
    );
    for (var n = r.uint(); n > 0; n--) {
      _set[r.ref<GameAgent>()] = {...r.ints()};
    }
    travel.snapRead(r);
  }

  List<String> _names = const [];

  /// Sets again what a snapshot of the chores does not hold.
  void restored() {
    for (final n in _names) {
      kept.keep(n, true);
    }
    _onParts.forEach(_setPart);
  }
}

// alloc-cold: once per layer and fight
/// Takes the layer of [c] off over [seconds]. A mod has moved its time, which the
/// session goes on with.
void letGo(GameSession s, chore.Controller c, double seconds) {
  if (seconds <= 0 || c.ownContribution <= 0) return c.kill();
  c
    ..manualTime = false
    ..looping = true
    ..fadeOut(seconds);
  s.animations.add(c);
}
