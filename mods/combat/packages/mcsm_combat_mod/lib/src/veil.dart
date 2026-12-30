// What is between the camera and the player. Bodies and trees fade out while they
// are in the way, and the player too where the camera has no room.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'fight.dart';
import 'float_key.dart';
import 'gait.dart' show rootOf;
import 'lens.dart';
import 'space_ground.dart';

final _alpha = symbolOfLua('Render Constant Alpha');

/// The veil of one agent.
final class _Veil {
  _Veil(this.agent);
  final Agent agent;

  /// The share of the agent that shows, 0 to 1.
  double shown = 1;

  /// The seconds for which a thing keeps its veil, and the rays of this frame that
  /// it stops.
  double holds = 0;
  int stops = 0;
}

/// The veils of the bodies and the trees in the scene of a fight.
final class Veils {
  final _bodies = <_Veil>[], _things = <_Veil>[], _player = <_Veil>[];

  final _at = Float64List(7), _hit = Float64List(3);

  // alloc-cold: once per fight
  /// Takes the characters of the scene of [player] in, and the things whose names
  /// begin with one of [thin].
  void begin(Agent player, List<String> thin) {
    _bodies.clear();
    _things.clear();
    _player
      ..clear()
      ..add(_Veil(player));
    for (final a in player.scene.handles) {
      if (thin.any(a.nameLower.startsWith)) _things.add(_Veil(a));
      if (a.data.kind != 'character' || a.data.skeleton == null) continue;
      if (!identical(a, player)) _bodies.add(_Veil(a));
    }
  }

  // alloc-cold: once per enemy
  /// Takes the enemy [a] in, who can come after the beginning.
  void take(Agent a) {
    if (!_bodies.any((b) => identical(b.agent, a))) _bodies.add(_Veil(a));
  }

  // alloc-cold: once per fight
  void end(GameSession s) {
    for (final l in [_bodies, _things, _player]) {
      for (final b in l) {
        if (b.shown < 1 && b.agent.alive) _show(s, b.agent, 1);
      }
      l.clear();
    }
  }

  /// Goes on by [dt] seconds, after the camera of [f].
  void update(GameSession s, double dt, Fight f) {
    _fadeBodies(s, dt, f);
    if (_things.isNotEmpty) _fadeThings(s, dt, f);
    // The head of the player would cover the enemies.
    final near = clampDouble((f.follow.away - 0.9) / 0.8, _least, 1);
    _fade(s, _player[0], near, dt);
  }

  /// The least share of the player and of a tree that shows.
  static const _least = 0.35, _tree = 0.1;

  /// Fades the bodies at the camera and on the way from it to the player. An enemy
  /// on the way keeps a part of itself, as it may be about to strike.
  void _fadeBodies(GameSession s, double dt, Fight f) {
    final cx = f.follow.x, cz = f.follow.z;
    final dx = f.x - cx, dz = f.z - cz, way = rootOf(dx * dx + dz * dz);
    if (way < 1e-3) return;
    final fx = dx / way, fz = dz / way;
    final sn = libm.sin(f.follow.yaw), cs = libm.cos(f.follow.yaw);
    for (var i = 0; i < _bodies.length; i++) {
      final b = _bodies[i], a = b.agent;
      if (!a.alive || a.hidden) continue;
      a.liveInto(_at, 0);
      final px = _at[0] - cx, pz = _at[2] - cz;
      final along = px * fx + pz * fz, aside = (px * fz - pz * fx).abs();
      // One at the camera hides more than the player alone. The camera looks past
      // the player, thus the way of the look counts too.
      final ahead = px * sn + pz * cs, beside = (px * cs - pz * sn).abs();
      final near =
          along > -0.3 && along < 1.6 && aside < 0.9 ||
          ahead > 0 && ahead < 1.5 && beside < 0.8;
      final between = along > 0 && along < way - 0.45 && aside < 0.6;
      final to = near
          ? 0.0
          : between
          ? (f.enemies.fights(a) ? 0.25 : 0.0)
          : 1.0;
      _fade(s, b, to, dt);
    }
  }

  /// Fades the trees before the player, before the enemy that attacks and before
  /// the camera.
  void _fadeThings(GameSession s, double dt, Fight f) {
    for (var i = 0; i < _things.length; i++) {
      _things[i].holds -= dt;
    }
    if (f.ground case final SpaceGround g) {
      final c = f.follow, by = f.camera.watched;
      for (var i = 0; i < 5; i++) {
        var tx = f.x, ty = f.y + 1.6 - 0.5 * i, tz = f.z;
        if (i == 4) {
          if (by == null) break;
          tx = by.x;
          ty = by.y + 1.2;
          tz = by.z;
        } else if (i == 3) {
          final flat = libm.cos(c.tilt) * 1.5;
          tx = c.x + libm.sin(c.yaw) * flat;
          ty = c.y - libm.sin(c.tilt) * 1.5;
          tz = c.z + libm.cos(c.yaw) * flat;
        }
        if (g.thinOn(c.x, c.y, c.z, tx, ty, tz, _hit)) _hold(_nearest(), 0.3);
      }
      _fadeWide(f, g);
    }
    for (var i = 0; i < _things.length; i++) {
      final b = _things[i];
      if (b.agent.alive) _fade(s, b, b.holds > 0 ? _tree : 1, dt);
    }
  }

  static void _hold(_Veil? b, double seconds) {
    if (b != null && b.holds < seconds) b.holds = seconds;
  }

  /// The columns and the rows of the rays through the frame, as shares of the way
  /// to its edges.
  static const _columns = [-0.9, -0.65, -0.35, 0.35, 0.65, 0.9];
  static const _rows = [-0.5, 0.1];

  /// Fades a tree nearer than the player that covers a sixth of the frame, also
  /// beside the player.
  void _fadeWide(Fight f, SpaceGround g) {
    for (var i = 0; i < _things.length; i++) {
      _things[i].stops = 0;
    }
    final c = f.follow, sn = libm.sin(c.yaw), cs = libm.cos(c.yaw);
    final st = libm.sin(c.tilt), ct = libm.cos(c.tilt);
    final high = libm.tan(Lens.halfOf(f.lens.now)), wide = high * 16 / 9;
    final far = c.away - 0.4;
    for (var i = 0; i < _columns.length; i++) {
      for (var j = 0; j < _rows.length; j++) {
        final u = _columns[i] * wide, v = _rows[j] * high;
        final ahead = (ct + v * st) * far, up = (v * ct - st) * far;
        final tx = c.x + sn * ahead - cs * u * far;
        final tz = c.z + cs * ahead + sn * u * far;
        if (!g.thinOn(c.x, c.y, c.z, tx, c.y + up, tz, _hit)) continue;
        final b = _nearest();
        if (b != null && ++b.stops > 1) _hold(b, 1);
      }
    }
  }

  /// The thing whose place is the nearest one to [_hit].
  _Veil? _nearest() {
    _Veil? out;
    var best = double.infinity;
    for (var i = 0; i < _things.length; i++) {
      final b = _things[i];
      if (!b.agent.alive || b.agent.hidden) continue;
      b.agent.liveInto(_at, 0);
      final dx = _at[0] - _hit[0], dz = _at[2] - _hit[2];
      final d = dx * dx + dz * dz;
      if (d >= best) continue;
      best = d;
      out = b;
    }
    return out;
  }

  /// Brings [b] nearer to the share [to].
  static void _fade(GameSession s, _Veil b, double to, double dt) {
    if (b.shown == to) return;
    final step = dt / 0.1;
    b.shown += clampDouble(to - b.shown, -step, step);
    _show(s, b.agent, b.shown);
  }

  /// Lets the share [shown] of [a] and of all that hangs on it show.
  static void _show(GameSession s, Agent a, double shown) {
    if (shown >= 1) {
      s.runtime.agentTransientSet(a.name, entry: a.data).remove(_alpha);
    } else {
      setFloat(s, a, _alpha, shown);
    }
    final kids = a.liveChildren;
    for (var i = 0; i < kids.length; i++) {
      _show(s, kids[i], shown);
    }
  }

  void snapWrite(SnapWriter w) {
    for (final l in [_bodies, _things, _player]) {
      w.list(l, (b) {
        w
          ..ref(b.agent)
          ..f64(b.shown)
          ..f64(b.holds);
      });
    }
  }

  void snapRead(SnapReader r) {
    for (final l in [_bodies, _things, _player]) {
      r.listInto(
        l,
        () => _Veil(r.ref<Agent>())
          ..shown = r.f64()
          ..holds = r.f64(),
      );
    }
  }
}
