// The blocks that the player puts into the place of a fight.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'block_values.dart';
import 'feet.dart';
import 'fight.dart';
import 'float_key.dart';
import 'gait.dart' show rootOf;
import 'ground_light.dart';
import 'shown.dart';
import 'siege.dart';
import 'space_ground.dart';

final _size = symbolOfLua('Render Global Scale');
final _colour = symbolOfLua('Render Diffuse Color');

/// A block that is there.
final class Block {
  Block(this.bx, this.by, this.bz, this.agent, this.press);

  /// Its place in the blocks of the space, and what the frame shows of it.
  final int bx, bz;
  int by;
  final GameAgent agent;

  /// The number of the press that put it.
  final int press;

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
/// They are a thing in the hand like the sword, and the second button puts them.
/// The look decides where: at the side of what it meets near the player, else
/// before the player, and in a jump under the feet. The held button goes on, with
/// a wall across the look where that goes far: first up, then to the sides.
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

  /// The seconds until the held button puts the next one, those since a press
  /// that has put none yet, or -1, and those for which the button has been held,
  /// or -1.
  double _wait = 0, _press = -1, _held = -1;

  /// The number of presses so far.
  int _presses = 0;

  /// Whether the button goes on with a wall, the middle of that at the height of
  /// the feet, whether it goes along x, and the side that comes first.
  bool _walls = false, _alongX = false;
  double _wx = 0, _wy = 0, _wz = 0;
  int _first = 1;

  /// The place of the next block, and whether there is one. The screen shows it
  /// while the blocks are in the hand.
  int tx = 0, ty = 0, tz = 0;
  bool aims = false;

  /// The blocks that enemies struck since the last frame.
  final struck = <Block>[];

  /// The enemies who break them.
  final Siege siege;

  final light = GroundLight();
  final _under = Float64List(3);

  /// What is there before the ground of a restored fight is.
  List<int> _put = const [];

  SpaceBlocks? get space => switch (fight.ground) {
    final SpaceGround g => g.blocks,
    _ => null,
  };

  /// Whether the player can build here, and whether there is a block for it now.
  bool get isOn => values.mesh.isNotEmpty && values.count > 0;
  bool get canBuild => isOn && left > 0 && space != null;

  // alloc-cold: once per fight
  /// The names and the meshes of what the scripts have to make.
  static List<(String, String)> things(BlockValues v) => [
    if (v.mesh.isNotEmpty && v.count > 0) ...[
      ('held', v.mesh),
      ...GroundLight.things,
      for (var i = 0; i < v.most; i++) ('block', v.mesh),
      for (var i = 0; i < 2 * v.pieces.count; i++) ('chip', v.mesh),
      if (v.crack.isNotEmpty)
        for (var i = 0; i < v.breakers + 1; i++) ('crack', v.crack),
    ],
  ];

  // alloc-cold: once per thing and fight
  /// Takes the thing [a] that a script made. False for one of another kind.
  bool take(GameSession s, String name, GameAgent a) {
    if (light.take(s, name, a, fight.player)) return true;
    if (name != 'block' && name != 'crack') return false;
    if (_agents.isEmpty && all.isEmpty) _measure(s);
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

  /// The middle of the mesh, which can stand on its origin.
  List<double> _middle = const [0, 0, 0];

  /// The height of that.
  double get rise => _middle[1];

  // alloc-cold: once per fight
  void _measure(GameSession s) {
    final b = meshBox(s.slice.root, values.mesh);
    if (b == null) return;
    _middle = [for (var i = 0; i < 3; i++) (b[i] + b[3 + i]) / 2];
  }

  // alloc-cold: once per fight
  /// Gives the block in the hand [a] its size and its place there.
  void fits(GameSession s, GameAgent a) {
    _measure(s);
    final k = values.size, at = values.at;
    s.runtime
        .agentTransientSet(a.name, entry: a.data)
        .setLocal(_size, 'float', k);
    a.setLocal(
      at[0] - _middle[0] * k,
      at[1] - _middle[1] * k,
      at[2] - _middle[2] * k,
      0,
      0,
      0,
      1,
    );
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
      if (space case final g?) _stand(b, g);
    }
    aims = false;
    _wait = math.max(0.0, _wait - dt);
    if (!fight.hands.blocksOut || !canBuild) {
      _press = _held = -1;
      return;
    }
    final c = fight.controls;
    if (c.uses) {
      _press = _held = 0;
      _presses++;
      _walls = false;
    } else {
      if (_press >= 0) _press += dt;
      if (_press > values.early) _press = -1;
      _held = c.guard && _held >= 0 ? _held + dt : -1;
    }
    final wants = _press >= 0 || _held >= values.after && _wait == 0;
    if (fight.feet.inAir) {
      final beside = _aimAtLook(walls: true);
      aims = beside || _aimUnder();
      if (wants && aims && (beside || _isUnder)) _puts(s, under: !beside);
      return;
    }
    // Before the next block of the held button the screen shows its place.
    final goesOn = _held >= 0 && _press < 0;
    aims = goesOn && _walls ? _aimWall() : _aimAtLook(goesOn: goesOn);
    if (!aims && !goesOn) {
      aims = _aimAhead();
      if (aims && wants) _walls = true;
    }
    if (aims && wants) _puts(s, under: false);
  }

  /// Puts a block to the place that was found.
  void _puts(GameSession s, {required bool under}) {
    _press = -1;
    _wait = values.every;
    if (_agents.isEmpty || !space!.put(tx, ty, tz)) return;
    left--;
    final g = space!;
    // alloc: once per block
    final b = Block(tx, ty, tz, _agents.removeLast(), _presses);
    all.add(b);
    lit(s, b.agent, b);
    show(s, b.agent, true);
    _pop(s, b);
    _stand(b, g);
    fight
      ..impact.says(values.places, 1)
      ..hands.put(under: under)
      ..did.add('build');
  }

  // alloc-cold: once per block and piece
  /// Gives [a], the block [b] or a piece of it, the light of the ground there.
  void lit(GameSession s, GameAgent a, Block b) {
    final has = space?.lightUnder(b.bx, b.by, b.bz, _under) ?? false;
    final like = fight.attack.swordOf(s) ?? fight.player;
    light.lights(s, a, has ? _under : null, player: fight.player, like: like);
  }

  /// Shows the block [b] at its place in the space [g].
  void _stand(Block b, SpaceBlocks g) {
    final x = g.xOf(b.bx) + 0.5, y = g.yOf(b.by) + 0.5 + b.drop;
    final z = g.zOf(b.bz) + 0.5;
    final k = _sizeOf(b), m = _middle;
    b.agent.placeWorld(x - m[0] * k, y - m[1] * k, z - m[2] * k, 0, 0, 0, 1);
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
  double _sizeOf(Block b) {
    final t = math.min(1.0, b.age / values.pops);
    return t >= 1 ? 1 : 0.72 + 0.6 * t - 0.32 * t * t;
  }

  void _pop(GameSession s, Block b) => setFloat(s, b.agent, _size, _sizeOf(b));

  /// Finds the place under the feet of a player in the air.
  bool _aimUnder() {
    final f = fight, g = space!;
    final under = g.grid.groundAt(f.x, f.feet.y, f.z, half: 0.05, down: 3);
    if (!under.isFinite) return false;
    tx = g.blockX(f.x);
    ty = g.blockY(under + _onGround);
    tz = g.blockZ(f.z);
    return _isFree(leaves: true);
  }

  /// Whether the feet are above the place under them.
  bool get _isUnder => fight.feet.y >= space!.yOf(ty) + 1;

  /// The way above the ground at which the block on it begins, as a path or a
  /// carpet is some hundredths high.
  static const _onGround = 0.3;

  final _hit = SpaceHit();

  /// Finds the place at the side of a block or on the ground that the middle of
  /// the frame shows near the player. With [walls] the ground does not count. The
  /// button that [goesOn] puts nothing at the sides of its own blocks, which come
  /// before the look as soon as they are there.
  bool _aimAtLook({bool walls = false, bool goesOn = false}) {
    final f = fight, c = f.follow, g = space!, reach = values.reach;
    final flat = libm.cos(c.tilt), dy = -libm.sin(c.tilt);
    final dx = libm.sin(c.yaw) * flat, dz = libm.cos(c.yaw) * flat;
    // From the depth of the player on, as nothing before it is meant.
    final from = c.away * 0.9, to = c.away + 2 * reach;
    final hit = g.grid.ray(
      c.x + dx * from,
      c.y + dy * from,
      c.z + dz * from,
      c.x + dx * to,
      c.y + dy * to,
      c.z + dz * to,
      _hit,
      mask: SpaceKind.body,
    );
    if (!hit) return false;
    final hx = _hit.x - f.x, hz = _hit.z - f.z;
    if (hx * hx + hz * hz > reach * reach) return false;
    if ((_hit.y - f.feet.y).abs() > reach) return false;
    final isSide = _hit.ny.abs() < 0.5;
    if (walls || goesOn) {
      final own = blockAt(
        _hit.x - _hit.nx * 0.05,
        _hit.y - _hit.ny * 0.05,
        _hit.z - _hit.nz * 0.05,
      );
      if (walls && !isSide) {
        // The block below the feet is the one to go higher from.
        if (own == null) return false;
        if (own.bx == g.blockX(f.x) && own.bz == g.blockZ(f.z)) return false;
      }
      if (goesOn && isSide && own != null && own.press == _presses) {
        return false;
      }
    }
    tx = g.blockX(_hit.x + _hit.nx * 0.05);
    ty = g.blockY(_hit.y + _hit.ny * _onGround);
    tz = g.blockZ(_hit.z + _hit.nz * 0.05);
    return _isFree();
  }

  /// Finds the first place of a wall across the look: on the ground under the line
  /// through the middle of the frame, [BlockValues.ahead] from the player. The
  /// camera looks over a shoulder, thus the player is not before it.
  bool _aimAhead() {
    final f = fight, c = f.follow, far = values.ahead;
    final sn = libm.sin(c.yaw), cs = libm.cos(c.yaw);
    // The wall stands in line with the blocks of the scene.
    _alongX = cs.abs() >= sn.abs();
    // How far the line passes beside the player, and how far the camera is back.
    final bx = f.x - c.x, bz = f.z - c.z, back = bx * sn + bz * cs;
    final aside = bx * cs - bz * sn;
    final way = back + rootOf(math.max(0.0, far * far - aside * aside));
    _wx = c.x + sn * way;
    _wy = f.y;
    _wz = c.z + cs * way;
    // The side to which the look points more comes first.
    _first = (_alongX ? sn : cs) >= 0 ? 1 : -1;
    return _aimWall();
  }

  /// Finds the next place of the wall: from the ground up in the middle, then
  /// beside it on both sides. It stays where it began while the player turns.
  bool _aimWall() {
    final f = fight, g = space!;
    final far = values.ahead + values.reach;
    final ex = _wx - f.x, ez = _wz - f.z;
    if (ex * ex + ez * ez > far * far) return false;
    for (var n = 0; n <= 2 * values.wide; n++) {
      final side = (n + 1) ~/ 2 * (n.isOdd ? _first : -_first);
      tx = g.blockX(_alongX ? _wx + side : _wx);
      tz = g.blockZ(_alongX ? _wz : _wz + side);
      final cx = g.xOf(tx) + 0.5, cz = g.zOf(tz) + 0.5;
      final top = g.grid.groundAt(cx, _wy + values.high + 0.1, cz, half: 0.2);
      // Before a pillar the ground is far below.
      if (!top.isFinite || top < _wy - values.reach) continue;
      if (top > _wy + values.high - 0.5) continue;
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
      of: b,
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
      ..doubles([_wait, _press, _held, _wx, _wy, _wz])
      ..int_(_presses)
      ..int_(_first)
      ..boolean(_walls)
      ..boolean(_alongX)
      ..doubles(_middle)
      ..list(_agents, w.ref)
      ..list(_cracks, w.ref)
      ..list(all, (b) {
        w
          ..int_(b.bx)
          ..int_(b.by)
          ..int_(b.bz)
          ..int_(b.press)
          ..ref(b.agent)
          ..ref(b.crack)
          ..doubles([b.age, b.hits, b.drop, b._speed]);
      });
    w.list(struck, (b) => w.int_(all.indexOf(b)));
    light.snapWrite(w);
    siege.snapWrite(w);
  }

  // alloc-cold: once per restore
  void snapRead(SnapReader r) {
    left = r.int_();
    final d = r.doubles();
    _wait = d[0];
    _press = d[1];
    _held = d[2];
    _wx = d[3];
    _wy = d[4];
    _wz = d[5];
    _presses = r.int_();
    _first = r.int_();
    _walls = r.boolean();
    _alongX = r.boolean();
    _middle = r.doubles();
    r
      ..listInto(_agents, r.ref<GameAgent>)
      ..listInto(_cracks, r.ref<GameAgent>)
      ..listInto(all, () {
        final x = r.int_(), y = r.int_(), z = r.int_();
        final press = r.int_();
        final b = Block(x, y, z, r.ref<GameAgent>(), press)
          ..crack = r.ref<GameAgent?>();
        final d = r.doubles();
        return b
          ..age = d[0]
          ..hits = d[1]
          ..drop = d[2]
          .._speed = d[3];
      });
    r.listInto(struck, () => all[r.int_()]);
    light.snapRead(r);
    siege.snapRead(r);
    _put = [
      for (final b in all) ...[b.bx, b.by, b.bz],
    ];
  }
}
