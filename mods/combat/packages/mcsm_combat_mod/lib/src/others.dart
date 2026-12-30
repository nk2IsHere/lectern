// The figures of the scene that have no part in a fight. One who walks past the
// player and cannot be hit looks like an enemy that ignores the player. So
// nobody without a part is near while the fight runs.
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'fight.dart';
import 'gait.dart' show rootOf;
import 'shown.dart';
import 'values.dart';

/// The values of the figures without a part.
final class OthersValues {
  OthersValues(ValueMap v)
    : rigs = [for (final n in v.texts('rigs')) n.toLowerCase()],
      from = v.number('from', 16),
      near = v.number('near', 12) {
    v.check();
  }

  /// The beginnings of the names of the skeletons that a figure has. Small
  /// animals have others and stay.
  final List<String> rigs;

  /// The distance to the player within which none is as the fight begins, and
  /// the one within which none is later.
  final double from, near;
}

/// The figures without a part in [fight].
final class Others {
  Others(this.fight);
  final Fight fight;

  /// All figures of the scene but for those who are with the player, and those
  /// of them that are out of the frame.
  final _all = <Agent>[], _away = <Agent>[];
  double _wait = 0;
  final _at = Float64List(7);

  /// Whether the fight took [a] out of the frame.
  bool took(Agent a) => _away.contains(a);

  /// Whether nobody has to go around [a], as a kept function.
  late final bool Function(Agent a) isNoBody = _isNoBody;
  bool _isNoBody(Agent a) => fight.enemies.of(a) != null || took(a);

  // alloc-cold: once per fight
  /// Takes those of the place that are never there and all who are near out of
  /// the frame. The agents [own] are with the player.
  void begin(GameSession s, List<String> own) {
    final names = {for (final n in own) n.toLowerCase()};
    final rigs = fight.values.others.rigs;
    final never = fight.values.place.hides;
    for (final a in fight.player.scene.handles) {
      if (names.contains(a.nameLower)) continue;
      final rig = (a.data.skeleton ?? '').toLowerCase();
      if (rigs.any(rig.startsWith)) _all.add(a);
      if (never.any(a.nameLower.startsWith)) _take(s, a);
    }
    _look(s, fight.values.others.from);
  }

  // alloc-cold: once per figure and fight
  void _take(GameSession s, Agent a) {
    _away.add(a);
    vanish(s, a, on: true);
  }

  /// Goes on by [dt] seconds.
  void update(GameSession s, double dt) {
    _wait -= dt;
    if (_wait > 0) return;
    _wait = 0.2;
    _look(s, fight.values.others.near);
  }

  void _look(GameSession s, double near) {
    final f = fight;
    for (var i = 0; i < _all.length; i++) {
      final a = _all[i];
      if (!a.alive || _away.contains(a) || !isShown(s, a)) continue;
      a.liveInto(_at, 0);
      final dx = _at[0] - f.x, dy = _at[1] - f.y, dz = _at[2] - f.z;
      if (rootOf(dx * dx + dy * dy + dz * dz) > near) continue;
      if (f.enemies.of(a) == null) _take(s, a);
    }
  }

  // alloc-cold: once per enemy and fight
  /// Gives back the agent [a], which now is an enemy.
  void joined(GameSession s, Agent a) {
    if (_away.remove(a)) vanish(s, a, on: false);
  }

  // alloc-cold: once per fight
  /// Gives all of them back to the game.
  void end(GameSession s) {
    for (final a in _away) {
      vanish(s, a, on: false);
    }
    _all.clear();
    _away.clear();
  }

  void snapWrite(SnapWriter w) => w
    ..f64(_wait)
    ..list(_all, w.ref)
    ..list(_away, w.ref);

  void snapRead(SnapReader r) {
    _wait = r.f64();
    r.listInto(_all, r.ref<Agent>);
    r.listInto(_away, r.ref<Agent>);
  }
}
