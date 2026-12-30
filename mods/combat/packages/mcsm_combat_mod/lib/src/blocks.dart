// The blocks that the player puts into the place of a fight.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'blast.dart';
import 'feet.dart';
import 'fight.dart';
import 'float_key.dart';
import 'gait.dart' show rootOf;
import 'impact.dart' show SoundPick;
import 'shown.dart';
import 'siege.dart';
import 'space_ground.dart';
import 'values.dart';

final _size = symbolOfLua('Render Global Scale');
final _colour = symbolOfLua('Render Diffuse Color');

/// The values of building.
final class BlockValues {
  BlockValues(ValueMap v)
    : mesh = v.text('mesh'),
      icon = v.text('icon'),
      count = v.number('count', 0).toInt(),
      most = v.number('most', 12).toInt(),
      ahead = v.number('ahead', 1.7),
      reach = v.number('reach', 3),
      high = v.number('high', 2).toInt(),
      wide = v.number('wide', 2).toInt(),
      early = v.number('early', 0.4),
      pops = v.number('pops', 0.14),
      holds = v.number('holds', 4),
      every = v.number('every', 0.2),
      breakers = v.number('breakers', 3).toInt(),
      rest = v.number('rest', 0.9),
      pieces = BlastValues(v.part('pieces')) {
    final c = v.part('cracks'), rows = c.number('of', 16);
    crack = c.text('mesh');
    stage = symbolOfLua('${c.text('texture')} - Move V');
    stages = [
      for (final n in c.numbers('stages', const [2, 5, 8])) n / rows,
    ];
    c.check();
    final g = v.part('gains');
    byBlast = g.number('blast', 0).toInt();
    byArmour = g.number('armour', 0).toInt();
    g.check();
    places = SoundPick.list(v, 'places');
    struck = SoundPick.list(v, 'struck');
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

  /// The blows of an enemy that a block takes.
  final double holds;

  /// The mesh of the cracks, the property that moves its texture, and how far it
  /// is moved after each blow but the last.
  late final String crack;
  late final int stage;
  late final List<double> stages;

  /// The most enemies who break blocks at once, and the least seconds between two
  /// blows of one of them.
  final int breakers;
  final double rest;

  /// How many the player gets when a creeper goes off and when one with an armour
  /// is beaten.
  late final int byBlast, byArmour;

  /// The small pieces of a broken one.
  final BlastValues pieces;
  late final List<SoundPick> places, struck, breaks;
}

/// A block that is there.
final class Block {
  Block(this.bx, this.by, this.bz, this.agent);

  /// Its place in the blocks of the space, and what the frame shows of it.
  final int bx, bz;
  int by;
  final GameAgent agent;

  /// The seconds since it came.
  double age = 0;

  /// The blows that it took, and what shows its cracks.
  double hits = 0;
  GameAgent? crack;

  /// How far it still has to fall, and how fast it does.
  double drop = 0, _speed = 0;
}

/// The blocks of [fight].
///
/// A press puts one block before the player or, in a jump, under the feet. The
/// held key goes on with a wall across the look: first up, then to the sides.
final class Blocks {
  Blocks(this.fight) : left = fight.values.blocks.count, siege = Siege(fight);
  final Fight fight;
  BlockValues get values => fight.values.blocks;

  /// The blocks that the player still has, and those that are there.
  int left;
  final all = <Block>[];

  /// The agents that no block has.
  final _agents = <GameAgent>[];

  /// The cracks that no block has.
  final _cracks = <GameAgent>[];

  /// The seconds until the held key puts the next one, and those since a press
  /// in a jump, or -1.
  double _wait = 0, _press = -1;

  /// The place of the next block, and whether there is one. The screen shows it
  /// while the key is held.
  int tx = 0, ty = 0, tz = 0;
  bool aims = false;

  /// The blocks that enemies struck since the last frame.
  final struck = <Block>[];

  /// The enemies who break them.
  final Siege siege;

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
    if (v.mesh.isNotEmpty && v.count > 0) ...[
      for (var i = 0; i < v.most; i++) ('block', v.mesh),
      for (var i = 0; i < 3 * v.pieces.count; i++) ('chip', v.mesh),
      if (v.crack.isNotEmpty)
        for (var i = 0; i < v.breakers + 1; i++) ('crack', v.crack),
    ],
  ];

  // alloc-cold: once per thing and fight
  /// Takes the thing [a] that a script made. False for one of another kind.
  bool take(GameSession s, String name, GameAgent a) {
    if (name != 'block' && name != 'crack') return false;
    lightAs(s, fight.attack.swordOf(s) ?? fight.player, a);
    show(s, a, false);
    if (name == 'block') {
      _agents.add(a);
      return true;
    }
    s.runtime.agentTransientSet(a.name, entry: a.data)
      ..setLocal(_colour, 'Color', const [0.03, 0.02, 0.01, 1.0])
      ..setLocal(_size, 'float', 0.98);
    _cracks.add(a);
    return true;
  }

  // alloc-cold: once per restore
  /// The blocks for the ground that comes back.
  List<int> takePut() {
    final out = _put;
    _put = const [];
    return out;
  }

  /// The player gets [n] more, up to the most.
  void gains(int n) {
    if (isOn) left = math.min(left + n, values.most - all.length);
  }

  /// Goes on by [dt] seconds with the keys of the player.
  void update(GameSession s, double dt) {
    for (var i = 0; i < struck.length; i++) {
      strikes(s, struck[i]);
    }
    struck.clear();
    for (var i = 0; i < all.length; i++) {
      final b = all[i];
      if (b.drop > 0) _drops(b, dt);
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
    // alloc: once per block
    final b = Block(tx, ty, tz, _agents.removeLast()), g = space!;
    all.add(b);
    _stand(b, g);
    show(s, b.agent, true);
    _pop(s, b);
    fight.impact.says(values.places, 1);
    fight.did.add('build');
  }

  /// Shows the block [b] at its place in the space [g].
  void _stand(Block b, SpaceBlocks g) {
    final x = g.xOf(b.bx) + 0.5, y = g.yOf(b.by) + 0.5 + b.drop;
    final z = g.zOf(b.bz) + 0.5;
    b.agent.placeWorld(x, y, z, 0, 0, 0, 1);
    b.crack?.placeWorld(x, y, z, 0, 0, 0, 1);
  }

  /// Goes on with the fall of [b]. A body on it falls by itself.
  void _drops(Block b, double dt) {
    b
      .._speed += Feet.gravity * dt
      ..drop = math.max(0.0, b.drop - b._speed * dt);
    if (b.drop == 0) b._speed = 0;
    if (space case final g?) _stand(b, g);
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

  /// The block at the place [x], [y], [z], or null.
  Block? blockAt(double x, double y, double z) {
    final g = space;
    if (g == null) return null;
    final bx = g.blockX(x), by = g.blockY(y), bz = g.blockZ(z);
    for (var i = 0; i < all.length; i++) {
      final b = all[i];
      if (b.bx == bx && b.by == by && b.bz == bz) return b;
    }
    return null;
  }

  /// The block on the way from [ax], [ay], [az] to [bx], [by], [bz], or null when
  /// none is there or the scene itself is before it.
  Block? between(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final g = space;
    if (g == null || all.isEmpty) return null;
    if (!g.grid.ray(ax, ay, az, bx, by, bz, _hit, mask: SpaceKind.body)) {
      return null;
    }
    return blockAt(
      _hit.x - _hit.nx * 0.05,
      _hit.y - _hit.ny * 0.05,
      _hit.z - _hit.nz * 0.05,
    );
  }

  // alloc-cold: some times in a fight
  /// An enemy strikes the block [b]. Its cracks grow until it breaks.
  void strikes(GameSession s, Block b) {
    if (!all.contains(b)) return;
    b.hits++;
    if (b.hits >= values.holds) return breaks(s, b);
    fight.impact.says(values.struck, 1);
    if (b.crack == null && _cracks.isNotEmpty) {
      b.crack = _cracks.removeLast();
      show(s, b.crack!, true);
    }
    final a = b.crack;
    if (a == null) return;
    final n = math.min(b.hits.toInt(), values.stages.length) - 1;
    setFloat(s, a, values.stage, values.stages[n]);
    if (space case final g?) _stand(b, g);
  }

  // alloc-cold: some times in a fight
  /// Breaks the block [b]. Those on it come down.
  void breaks(GameSession s, Block b) {
    if (!all.remove(b)) return;
    final g = space;
    g?.take(b.bx, b.by, b.bz);
    show(s, b.agent, false);
    _agents.add(b.agent);
    if (b.crack case final a?) {
      show(s, a, false);
      _cracks.add(a);
    }
    fight.impact.says(values.breaks, 1);
    if (g == null) return;
    fight.blasts.crumble(
      s,
      values.pieces,
      g.xOf(b.bx) + 0.5,
      g.yOf(b.by),
      g.zOf(b.bz) + 0.5,
    );
    for (var y = b.by + 1; ; y++) {
      final i = all.indexWhere(
        (o) => o.bx == b.bx && o.bz == b.bz && o.by == y,
      );
      if (i < 0) return;
      g
        ..take(b.bx, y, b.bz)
        ..put(b.bx, y - 1, b.bz);
      all[i]
        ..by = y - 1
        ..drop += 1;
    }
  }

  // alloc-cold: once per snapshot
  void snapWrite(SnapWriter w) {
    w
      ..int_(left)
      ..doubles([_wait, _press])
      ..list(_agents, w.ref)
      ..list(_cracks, w.ref)
      ..list(all, (b) {
        w
          ..int_(b.bx)
          ..int_(b.by)
          ..int_(b.bz)
          ..ref(b.agent)
          ..ref(b.crack)
          ..doubles([b.age, b.hits, b.drop, b._speed]);
      });
    w.list(struck, (b) => w.int_(all.indexOf(b)));
    siege.snapWrite(w);
  }

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    left = r.int_();
    final d = r.doubles();
    _wait = d[0];
    _press = d[1];
    r
      ..listInto(_agents, r.ref<GameAgent>)
      ..listInto(_cracks, r.ref<GameAgent>)
      ..listInto(all, () {
        final x = r.int_(), y = r.int_(), z = r.int_();
        final b = Block(x, y, z, r.ref<GameAgent>())
          ..crack = r.ref<GameAgent?>();
        final d = r.doubles();
        return b
          ..age = d[0]
          ..hits = d[1]
          ..drop = d[2]
          .._speed = d[3];
      });
    r.listInto(struck, () => all[r.int_()]);
    siege.snapRead(r);
    _put = [
      for (final b in all) ...[b.bx, b.by, b.bz],
    ];
  }
}
