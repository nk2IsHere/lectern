// The bodies between the camera and the player. They fade out while they are
// in the way.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

final _alpha = symbolOfLua('Render Constant Alpha');

/// The veil of one body.
final class _Body {
  _Body(this.agent);
  final GameAgent agent;

  /// The share of the body that shows, 0 to 1.
  double shown = 1;
}

/// The veils of the bodies in the scene of a fight.
final class Veils {
  final _bodies = <_Body>[];

  /// The player, who covers the frame when the camera has no room behind.
  _Body? _own;
  final _at = Float64List(7);

  // alloc-cold: once per fight
  /// Takes the characters of the scene of [player] in.
  void begin(GameAgent player) {
    _bodies.clear();
    _own = _Body(player);
    for (final a in player.scene.agents) {
      if (a.data.kind != 'character' || a.data.skeleton == null) continue;
      if (!identical(a, player)) _bodies.add(_Body(a));
    }
  }

  // alloc-cold: once per enemy
  /// Takes the enemy [a] in, who can come after the beginning.
  void take(GameAgent a) {
    if (!_bodies.any((b) => identical(b.agent, a))) _bodies.add(_Body(a));
  }

  // alloc-cold: once per fight
  void end(GameSession s) {
    for (final b in _bodies) {
      if (b.shown < 1) _show(s, b.agent, 1);
    }
    _bodies.clear();
    if (_own case final o? when o.shown < 1) _show(s, o.agent, 1);
    _own = null;
  }

  /// Fades the player to the share [to].
  void fade(GameSession s, double dt, double to) {
    final o = _own;
    if (o == null || o.shown == to) return;
    final step = dt / 0.12;
    o.shown += clampDouble(to - o.shown, -step, step);
    _show(s, o.agent, o.shown);
  }

  /// Fades the bodies at the camera [cx], [cz] and on the way from it to the
  /// player at [x], [z]. One of [fighters] on the way keeps a part of itself, as
  /// it may be about to strike.
  void update(
    GameSession s,
    double dt,
    double cx,
    double cz,
    double x,
    double z,
    bool Function(GameAgent) fighters,
  ) {
    final dx = x - cx, dz = z - cz, way = math.sqrt(dx * dx + dz * dz);
    if (way < 1e-3) return;
    final fx = dx / way, fz = dz / way;
    for (var i = 0; i < _bodies.length; i++) {
      final b = _bodies[i], a = b.agent;
      if (!a.alive || a.hidden) continue;
      a.worldInto(_at, 0);
      final px = _at[0] - cx, pz = _at[2] - cz;
      final along = px * fx + pz * fz, aside = (px * fz - pz * fx).abs();
      // One at the camera hides more than the player alone.
      final near = along > -0.3 && along < 1.6 && aside < 0.9;
      final between = along > 0 && along < way - 0.45 && aside < 0.6;
      final to = near
          ? 0.0
          : between
          ? (fighters(a) ? 0.25 : 0.0)
          : 1.0;
      if (b.shown == to) continue;
      final step = dt / 0.1;
      b.shown += clampDouble(to - b.shown, -step, step);
      _show(s, a, b.shown);
    }
  }

  /// Lets the share [shown] of [a] and of all that hangs on it show.
  static void _show(GameSession s, GameAgent a, double shown) {
    final p = s.runtime.agentTransientSet(a.name, entry: a.data);
    if (shown >= 1) {
      p.remove(_alpha);
    } else {
      p.setLocal(_alpha, 'float', shown);
    }
    final kids = a.children;
    for (var i = 0; i < kids.length; i++) {
      _show(s, kids[i], shown);
    }
  }

  void snapWrite(SnapWriter w) {
    void body(_Body b) => w
      ..ref(b.agent)
      ..f64(b.shown);
    w
      ..list(_bodies, body)
      ..list([?_own], body);
  }

  void snapRead(SnapReader r) {
    _Body body() => _Body(r.ref<GameAgent>())..shown = r.f64();
    r.listInto(_bodies, body);
    final own = <_Body>[];
    r.listInto(own, body);
    _own = own.firstOrNull;
  }
}
