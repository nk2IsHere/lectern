// The blocks that the player puts into the place of a fight.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'float_key.dart';
import 'gait.dart' show rootOf;
import 'impact.dart' show SoundPick;
import 'shown.dart';
import 'space_ground.dart';
import 'values.dart';

final _size = symbolOfLua('Render Global Scale');

/// The values of building.
final class BlockValues {
  BlockValues(ValueMap v)
    : mesh = v.text('mesh'),
      icon = v.text('icon'),
      count = v.number('count', 0).toInt(),
      most = v.number('most', 12).toInt(),
      every = v.number('every', 0.2),
      ahead = v.number('ahead', 1.7),
      reach = v.number('reach', 3),
      high = v.number('high', 2).toInt(),
      wide = v.number('wide', 2).toInt(),
      early = v.number('early', 0.4),
      pops = v.number('pops', 0.14) {
    places = SoundPick.list(v, 'places');
    breaks = SoundPick.list(v, 'breaks');
    v.check();
  }

  /// The mesh of a block, a cube of one unit around its middle, and its picture
  /// in an inventory.
  final String mesh, icon;

  /// The blocks at the start of a fight and the most that the player has.
  final int count, most;

  /// The seconds from one block to the next while the key is held.
  final double every;

  /// The way before the player at which a block stands, and the longest one at
  /// which the look can choose a place.
  final double ahead, reach;

  /// The blocks of a wall above each other, and beside the middle one to each
  /// side.
  final int high, wide;

  /// The seconds for which a press in a jump waits until the feet are high
  /// enough for a block under them.
  final double early;

  /// The seconds in which a new block comes to its size.
  final double pops;
  late final List<SoundPick> places, breaks;
}

/// A block that is there.
final class Block {
  Block(this.bx, this.by, this.bz, this.agent);

  /// Its place in the blocks of the space, and what the frame shows of it.
  final int bx, by, bz;
  final GameAgent agent;

  /// The seconds since it came.
  double age = 0;
}

/// The blocks of [fight].
///
/// A press puts one block before the player or, in a jump, under the feet. The
/// held key goes on with a wall across the look: first up, then to the sides.
final class Blocks {
  Blocks(this.fight) : left = fight.values.blocks.count;
  final Fight fight;
  BlockValues get values => fight.values.blocks;

  /// The blocks that the player still has, and those that are there.
  int left;
  final all = <Block>[];

  /// The agents that no block has.
  final _agents = <GameAgent>[];

  /// The seconds until the held key puts the next one, and those since a press
  /// in a jump, or -1.
  double _wait = 0, _press = -1;

  /// The place of the next block, and whether there is one. The screen shows it
  /// while the key is held.
  int tx = 0, ty = 0, tz = 0;
  bool aims = false;

  /// What is there before the ground of a restored fight is.
  List<int> _put = const [];

  SpaceBlocks? get space => switch (fight.ground) {
    final SpaceGround g => g.blocks,
    _ => null,
  };

  /// Whether the player can build here.
  bool get isOn => values.mesh.isNotEmpty && values.count > 0;

  // alloc-cold: once per fight
  /// The names and the meshes of what the scripts have to make.
  static List<(String, String)> things(BlockValues v) => [
    if (v.mesh.isNotEmpty && v.count > 0)
      for (var i = 0; i < v.most; i++) ('block', v.mesh),
  ];

  // alloc-cold: once per thing and fight
  /// Takes the thing [a] that a script made. False for one of another kind.
  bool take(GameSession s, String name, GameAgent a) {
    if (name != 'block') return false;
    lightAs(s, fight.attack.swordOf(s) ?? fight.player, a);
    show(s, a, false);
    _agents.add(a);
    return true;
  }

  // alloc-cold: once per restore
  /// The blocks for the ground that comes back.
  List<int> takePut() {
    final out = _put;
    _put = const [];
    return out;
  }

  /// Goes on by [dt] seconds with the keys of the player.
  void update(GameSession s, double dt) {
    for (var i = 0; i < all.length; i++) {
      final b = all[i];
      if (b.age >= values.pops) continue;
      b.age += dt;
      _pop(s, b);
    }
    aims = false;
    if (!isOn || space == null) return;
    final c = fight.controls;
    _wait = math.max(0.0, _wait - dt);
    if (c.builds) _press = 0;
    if (fight.feet.inAir) {
      if (_press < 0) return;
      _press += dt;
      if (_press > values.early) _press = -1;
      if (left > 0 && _aimUnder()) _puts(s);
      return;
    }
    // A press shortly before the landing is one on the ground.
    final now = _press >= 0;
    _press = -1;
    if (!c.build && !now || left == 0 || !fight.player.alive) return;
    aims = _aim();
    if (!aims || !now && _wait > 0) return;
    _puts(s);
    aims = left > 0 && _aim();
  }

  /// Puts a block to the place that [_aim] found.
  void _puts(GameSession s) {
    _press = -1;
    _wait = values.every;
    if (_agents.isEmpty || !space!.put(tx, ty, tz)) return;
    left--;
    final b = Block(tx, ty, tz, _agents.removeLast()), g = space!;
    all.add(b);
    b.agent.placeWorld(
      g.xOf(tx) + 0.5,
      g.yOf(ty) + 0.5,
      g.zOf(tz) + 0.5,
      0,
      0,
      0,
      1,
    );
    show(s, b.agent, true);
    _pop(s, b);
    fight.impact.says(values.places, 1);
    fight.did.add('build');
  }

  /// A new block is a little larger for a moment before it has its size.
  void _pop(GameSession s, Block b) {
    final t = math.min(1.0, b.age / values.pops);
    setFloat(s, b.agent, _size, t >= 1 ? 1 : 0.72 + 0.6 * t - 0.32 * t * t);
  }

  /// Finds the place under the feet of a player in the air. False while the feet
  /// are too low.
  bool _aimUnder() {
    final f = fight, g = space!;
    final under = g.grid.groundAt(f.x, f.feet.y, f.z, half: 0.05, down: 3);
    if (!under.isFinite) return false;
    tx = g.blockX(f.x);
    ty = g.blockY(under + _onGround);
    tz = g.blockZ(f.z);
    return f.feet.y >= g.yOf(ty) + 1 && _isFree(leaves: true);
  }

  /// The way above the ground at which the block on it begins, as a path or a
  /// carpet is some hundredths high.
  static const _onGround = 0.3;

  /// Finds the place of the next block before the player. False without one. A look
  /// down chooses the place itself. The usual one goes far over the ground there.
  bool _aim() => fight.follow.tilt > _down && _aimAtLook() || _aimAhead();
  static const _down = 0.45;

  final _hit = SpaceHit();

  /// Finds the place at the side of a block or on the ground that the middle of
  /// the frame shows near the player.
  bool _aimAtLook() {
    final f = fight, c = f.follow, g = space!, far = c.away + values.reach;
    final flat = libm.cos(c.tilt) * far;
    final hit = g.grid.ray(
      c.x,
      c.y,
      c.z,
      c.x + libm.sin(c.yaw) * flat,
      c.y - libm.sin(c.tilt) * far,
      c.z + libm.cos(c.yaw) * flat,
      _hit,
      mask: SpaceKind.body,
    );
    if (!hit) return false;
    final dx = _hit.x - f.x, dz = _hit.z - f.z;
    if (dx * dx + dz * dz > values.reach * values.reach) return false;
    // Not what stands between the camera and the player.
    if (dx * libm.sin(c.yaw) + dz * libm.cos(c.yaw) < 0.4) return false;
    tx = g.blockX(_hit.x + _hit.nx * 0.05);
    ty = g.blockY(_hit.y + _hit.ny * _onGround);
    tz = g.blockZ(_hit.z + _hit.nz * 0.05);
    return _isFree();
  }

  /// Finds the next place of a wall across the look: from the ground up before
  /// the player, then beside it on both sides.
  bool _aimAhead() {
    final f = fight, g = space!;
    final sn = libm.sin(f.follow.yaw), cs = libm.cos(f.follow.yaw);
    // The wall stands in line with the blocks of the scene.
    final alongX = cs.abs() >= sn.abs();
    final mx = f.x + sn * values.ahead, mz = f.z + cs * values.ahead;
    // The side to which the look points more comes first.
    final first = (alongX ? sn : cs) >= 0 ? 1 : -1;
    for (var n = 0; n <= 2 * values.wide; n++) {
      final side = (n + 1) ~/ 2 * (n.isOdd ? first : -first);
      final x = alongX ? mx + side : mx, z = alongX ? mz : mz + side;
      tx = g.blockX(x);
      tz = g.blockZ(z);
      final cx = g.xOf(tx) + 0.5, cz = g.zOf(tz) + 0.5;
      final top = g.grid.groundAt(cx, f.y + values.high + 0.1, cz, half: 0.2);
      if (!top.isFinite || top < f.y - 1.5) continue;
      if (top > f.y + values.high - 0.5) continue;
      ty = g.blockY(top + _onGround);
      if (_isFree()) return true;
    }
    return false;
  }

  /// Whether the place of the next block is free and within the fight. The feet
  /// of the player are above it with [leaves].
  bool _isFree({bool leaves = false}) {
    final f = fight, g = space!, ground = f.ground;
    if (!g.isFree(tx, ty, tz)) return false;
    final x = g.xOf(tx), y = g.yOf(ty), z = g.zOf(tz);
    if (ground is SpaceGround && !ground.holds(x + 0.5, y + 0.5, z + 0.5)) {
      return false;
    }
    if (!leaves && _meets(f.x, f.feet.y, f.z, x, y, z)) return false;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (o.alive && _meets(o.x, o.y, o.z, x, y, z)) return false;
    }
    for (var i = 0; i < f.friends.all.length; i++) {
      final o = f.friends.all[i];
      if (o.agent != null && _meets(o.x, o.feet.y, o.z, x, y, z)) return false;
    }
    for (var i = 0; i < f.beside.length; i++) {
      final o = f.beside[i];
      if (_meets(o.x, o.feet.y, o.z, x, y, z)) return false;
    }
    return true;
  }

  /// Whether a body with its feet at [px], [py], [pz] is in the block with the
  /// lowest corner [x], [y], [z].
  static bool _meets(
    double px,
    double py,
    double pz,
    double x,
    double y,
    double z,
  ) {
    if (py >= y + 1 - 0.02 || py + 1.8 <= y) return false;
    final dx = px < x ? x - px : (px > x + 1 ? px - x - 1 : 0.0);
    final dz = pz < z ? z - pz : (pz > z + 1 ? pz - z - 1 : 0.0);
    return dx * dx + dz * dz < 0.32 * 0.32;
  }

  // alloc-cold: once per blast
  /// A blast at [x], [y], [z] breaks all blocks within [radius]. Whatever goes off
  /// in a fight comes through here.
  void blast(GameSession s, double x, double y, double z, double radius) {
    final g = space;
    if (g == null) return;
    for (var i = all.length - 1; i >= 0; i--) {
      final b = all[i];
      final dx = _apart(x, g.xOf(b.bx)), dy = _apart(y, g.yOf(b.by));
      final dz = _apart(z, g.zOf(b.bz));
      if (rootOf(dx * dx + dy * dy + dz * dz) <= radius) breaks(s, b);
    }
  }

  static double _apart(double p, double low) => p < low
      ? low - p
      : p > low + 1
      ? p - low - 1
      : 0;

  // alloc-cold: some times in a fight
  /// Breaks the block [b].
  void breaks(GameSession s, Block b) {
    if (!all.remove(b)) return;
    space?.take(b.bx, b.by, b.bz);
    show(s, b.agent, false);
    _agents.add(b.agent);
    fight.impact.says(values.breaks, 1);
  }

  // alloc-cold: once per snapshot
  void snapWrite(SnapWriter w) {
    w
      ..int_(left)
      ..doubles([_wait, _press])
      ..list(_agents, w.ref)
      ..list(all, (b) {
        w
          ..int_(b.bx)
          ..int_(b.by)
          ..int_(b.bz)
          ..ref(b.agent)
          ..f64(b.age);
      });
  }

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    left = r.int_();
    final d = r.doubles();
    _wait = d[0];
    _press = d[1];
    r
      ..listInto(_agents, r.ref<GameAgent>)
      ..listInto(all, () {
        final x = r.int_(), y = r.int_(), z = r.int_();
        return Block(x, y, z, r.ref<GameAgent>())..age = r.f64();
      });
    _put = [
      for (final b in all) ...[b.bx, b.by, b.bz],
    ];
  }
}
