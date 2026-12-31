// The enemies who break the blocks of a player to whom no way leads.
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blocks.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show rootOf;
import 'space_ground.dart';
import 'target.dart';
import 'values_fight.dart';

/// A block that one enemy breaks, as somebody whom it fights.
final class Breach extends Target {
  Breach(this.fight) : super(fight.eyes) {
    view.wide = 0.35;
  }
  final Fight fight;

  /// The block, or null while nobody breaks one here.
  Block? block;

  @override
  bool get isThere => block != null;

  @override
  bool get mayBeHit => isThere;

  @override
  double get every => fight.values.blocks.rest;

  // alloc-cold: once per blow
  @override
  void reached(Foe o) {
    if (block case final b?) fight.blocks.struck.add(b);
  }

  /// Puts the view on the block, whose place one sees from its foot.
  void look() {
    final b = block, g = fight.blocks.space;
    if (b == null || g == null) return;
    view
      ..x = g.xOf(b.bx) + 0.5
      ..y = g.yOf(b.by)
      ..z = g.zOf(b.bz) + 0.5;
  }
}

/// Sends the nearest of the enemies who have no way to the player to the blocks
/// that are in it.
final class Siege {
  Siege(this.fight) {
    final v = fight.values.blocks;
    if (v.mesh.isEmpty || v.count <= 0) return;
    for (var i = 0; i < v.breakers; i++) {
      all.add(Breach(fight));
    }
    fight.enemies.targets.addAll(all);
  }
  final Fight fight;
  final all = <Breach>[];

  /// The seconds until it looks at the ways again.
  double _wait = 0;
  static const _every = 0.3;

  /// Goes on by [dt] seconds, before the enemies.
  void update(double dt) {
    if (all.isEmpty) return;
    final blocks = fight.blocks, ground = fight.ground;
    if (ground is! SpaceGround) return;
    if (blocks.all.isEmpty && !ground.isShut) return;
    for (var i = 0; i < all.length; i++) {
      final t = all[i];
      if (t.block != null && !blocks.all.contains(t.block)) _leaves(t);
      t.look();
    }
    _wait -= dt;
    if (_wait > 0) return;
    _wait = _every;
    _looks(ground);
  }

  // alloc-cold: some times a second while blocks are there
  void _looks(SpaceGround ground) {
    final foes = fight.foes;
    var shut = false;
    for (final o in foes) {
      final t = o.target;
      if (!_counts(o) || t != null && t is! Breach) continue;
      if (ground.leads(o.x, o.y, o.z)) {
        if (t != null) fight.enemies.turnTo(o, null);
      } else {
        shut = true;
      }
    }
    ground.isShut = shut;
    for (final t in all) {
      if (shut && foes.any((o) => o.alive && identical(o.target, t))) continue;
      _leaves(t);
      if (shut) _sends(t, ground);
    }
  }

  /// Whether [o] is one of those who can break a block.
  static bool _counts(Foe o) =>
      o.alive && o.values.manner == Manner.press && o.leap == null;

  /// Sends the nearest enemy without a way to the block that is best for it.
  void _sends(Breach t, SpaceGround ground) {
    Foe? who;
    for (final o in fight.foes) {
      if (!_counts(o) || o.target != null || o.striking >= 0) continue;
      if (ground.leads(o.x, o.y, o.z)) continue;
      if (who == null || o.away < who.away) who = o;
    }
    if (who == null) return;
    final g = ground.blocks;
    var best = double.infinity;
    Block? block;
    for (final b in fight.blocks.all) {
      final x = g.xOf(b.bx) + 0.5, y = g.yOf(b.by), z = g.zOf(b.bz) + 0.5;
      // The arms get to a block at the feet or at the head.
      if (y < who.y - 0.6 || y > who.y + 1.3) continue;
      final near = rootOf(_square(x - fight.x) + _square(z - fight.z));
      if (near > 5) continue;
      final way = rootOf(_square(x - who.x) + _square(z - who.z));
      // One with cracks comes first, and the lower one of two.
      final bad = way + near - 0.6 * b.hits + 0.3 * (y - who.y).abs();
      if (bad >= best) continue;
      best = bad;
      block = b;
    }
    if (block == null) return;
    t
      ..block = block
      ..look();
    fight.enemies.turnTo(who, t);
  }

  static double _square(double v) => v * v;

  void _leaves(Breach t) {
    t.block = null;
    for (var i = 0; i < fight.foes.length; i++) {
      final o = fight.foes[i];
      if (identical(o.target, t)) fight.enemies.turnTo(o, null);
    }
  }

  // alloc-cold: once per snapshot
  void snapWrite(SnapWriter w) {
    final blocks = fight.blocks.all, ground = fight.ground;
    w
      ..f64(_wait)
      ..boolean(ground is SpaceGround && ground.isShut);
    for (final t in all) {
      w.int_(t.block == null ? -1 : blocks.indexOf(t.block!));
      t.snapWrite(w);
    }
  }

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    _wait = r.f64();
    wasShut = r.boolean();
    for (final t in all) {
      final i = r.int_();
      t
        ..block = i < 0 ? null : fight.blocks.all[i]
        ..snapRead(r);
    }
  }

  /// Whether the player was shut off in a snapshot, for the ground that comes
  /// back.
  bool wasShut = false;
}
