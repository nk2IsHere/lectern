// The ground of a fight from the blocks of its scene.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';

import 'gait.dart' show rootOf;
import 'ground.dart';
import 'place.dart';
import 'values.dart';

/// The walls and floors of a scene. Its bodies keep to the walk boxes of the
/// game where there are some, and they go around what stands in them.
final class SpaceGround implements Ground {
  // alloc-cold: once per fight and restore
  SpaceGround._(
    this.set,
    this.blocks,
    this._ways,
    this._only,
    this._boxes,
    this._thick,
    this._thin,
  );

  // alloc-cold: once per fight and restore
  /// The ground of [space], which was cut from [set]. The fight stays in the
  /// [limits] of its place, or else in the walk [boxes]. Without both it stays in
  /// the box of the set. The camera has the spaces [thick] and [thin] of
  /// [thinOf], or else the whole one. The blocks of [put] are there from the
  /// start.
  factory SpaceGround(
    SpaceSet set,
    SceneSpace space,
    WalkBoxes? boxes, {
    LimitValues? limits,
    SceneSpace? thick,
    SceneSpace? thin,
    List<int> put = const [],
  }) {
    final live = SpaceBlocks(space, beside: [?thick?.grid]), at = live.floors;
    if (limits != null && !limits.isEmpty) {
      boxes = null;
      at.mark(PlaceMark.limits, (x, _, z) => limits.holds(x, z));
    } else if (boxes != null) {
      markWalkBoxes(at, boxes);
    } else {
      final [x0, _, z0, x1, _, z1] = set.box;
      at.mark(
        PlaceMark.limits,
        (x, _, z) => x > x0 + 1 && x < x1 - 1 && z > z0 + 1 && z < z1 - 1,
      );
    }
    live.restore(put);
    final only = boxes != null ? PlaceMark.boxes : PlaceMark.limits;
    return SpaceGround._(
      set,
      live,
      live.ways(only: only),
      only,
      boxes,
      thick != null ? live.beside(0) : (thin == null ? live.grid : null),
      thin?.grid,
    );
  }

  // alloc-cold: once per fight and restore
  /// Splits [set] into what stops a camera and the meshes whose names begin with
  /// one of [thin], through which a camera goes. Null without such a mesh.
  static ({SpaceSet thick, SpaceSet thin})? thinOf(
    SpaceSet set,
    List<String> thin,
  ) {
    SpaceSet only({required bool isThin}) => (
      folder: set.folder,
      meshes: [
        for (final m in set.meshes)
          if (thin.any(m.stem.toLowerCase().startsWith) == isThin) m,
      ],
      rules: set.rules,
      box: set.box,
      cell: set.cell,
      walkers: set.walkers,
    );
    final own = only(isThin: true);
    if (own.meshes.isEmpty) return null;
    return (thick: only(isThin: false), thin: own);
  }

  // alloc-cold: once per fight
  /// What the space of the shown scene is cut from, around the [limits], around
  /// the walk boxes or around the place [x], [y], [z]. Null without a scene.
  static SpaceSet? setOf(
    GameSession s,
    SpaceValues v,
    WalkBoxes? boxes,
    double x,
    double y,
    double z, [
    LimitValues? limits,
  ]) {
    final a = v.around;
    final box = limits != null && !limits.isEmpty
        ? limits.box(y)
        : (boxes == null ? null : walkBoxesBox(boxes));
    return spaceSetOf(
      s,
      box: box ?? [x - a, y - a / 2, z - a, x + a, y + a / 2, z + a],
      counts: (agent) {
        final name = agent.toLowerCase();
        if (v.leave.any(name.startsWith)) return false;
        if (v.take.any(name.startsWith)) return true;
        return null;
      },
    );
  }

  /// What the space was cut from, for a snapshot.
  final SpaceSet set;

  /// The space of this fight, with the blocks that come into it.
  final SpaceBlocks blocks;

  /// What stops a camera, and the things through which it goes.
  final SpaceGrid? _thick, _thin;
  final SpaceWays _ways;
  final int _only;
  final WalkBoxes? _boxes;
  late final _body = SpaceBody()
    ..floors = blocks.floors
    ..only = _only;

  /// The goal of the ways as it is now.
  double _x = 0, _z = 0;
  final _way = SpaceWay();
  final _hit = SpaceHit();

  /// The places of a field that a frame computes at most.
  static const _work = 1000;

  @override
  bool step(
    double x,
    double y,
    double z,
    double dx,
    double dz,
    Float64List out,
  ) {
    final b = _body
      ..x = x
      ..y = _outOfFloor(x, y, z)
      ..z = z;
    final free = b.walk(blocks.grid, dx, dz);
    out
      ..[0] = b.x
      ..[1] = b.y
      ..[2] = b.z
      ..[3] = b.ground;
    return free;
  }

  /// The height [y] of the feet, or that of the floor around them. The walk boxes
  /// of the game can lie some hundredths under the blocks, and feet in a block
  /// neither step nor jump.
  double _outOfFloor(double x, double y, double z) {
    final grid = blocks.grid;
    if (grid.groundAt(x, y, z, half: SpaceBody.halfWidth) != double.infinity) {
      return y;
    }
    final f = blocks.floors, p = f.at(x, y, z, around: 0.8);
    return p >= 0 && f.heights[p] > y ? f.heights[p] : y;
  }

  @override
  double edge(double x, double y, double z, double up) {
    final g = blocks.grid;
    for (var h = 0.5; h <= up + 0.01; h += 0.5) {
      final top = g.groundAt(x, y + h, z, half: 0.25, down: h - 0.05);
      if (!top.isFinite) continue;
      final b = blocks;
      if (b.indexOf(b.blockX(x), b.blockY(top - 0.5), b.blockZ(z)) < 0) break;
      final fits = g.fits(x, top, z, half: 0.25, height: 0.9);
      return fits && holds(x, top, z) ? top : double.infinity;
    }
    return double.infinity;
  }

  @override
  double under(double x, double y, double z) {
    final h = blocks.grid.groundAt(x, y + 1.1, z, half: 0.04, down: 2.2);
    // A wall that goes on, or nothing at all.
    return h.isFinite ? h : y;
  }

  @override
  double flight(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    final g = blocks.grid;
    return g.ray(ax, ay, az, bx, by, bz, _hit, mask: SpaceKind.body)
        ? _hit.share
        : 1;
  }

  @override
  double headroom(double x, double y, double z) =>
      // The feet can be blocks over the ground as a jump begins.
      blocks.grid.headroom(x, y, z, 7);

  @override
  double nearest(double x, double y, double z, Float64List out) {
    // First to the edge of the walk boxes, as a place far off them has none.
    var ax = x, az = z, off = 0.0;
    if (_boxes case final b?) {
      off = b.nearestFlat(x, y, z, out);
      if (!off.isFinite) return off;
      ax = out[0];
      az = out[2];
    }
    final f = blocks.floors, p = f.at(ax, y, az, up: 1.1);
    if (p < 0 || f.marks[p] & _only != _only) return double.infinity;
    if (!isShut && _ways.goal >= 0 && _ways.field[p] >= SpaceWays.far) {
      return double.infinity;
    }
    final c = f.columns[p];
    out
      ..[0] = f.xOf(c)
      ..[1] = f.heights[p]
      ..[2] = f.zOf(c);
    final dx = out[0] - ax, dz = out[2] - az;
    return off + rootOf(dx * dx + dz * dz);
  }

  @override
  void lead(double x, double y, double z) {
    _x = x;
    _z = z;
    _ways
      ..aim(x, y, z)
      ..work(_work);
  }

  @override
  double way(double x, double y, double z, Float64List out) {
    var gx = _x, gz = _z, jump = 0.0, length = 0.0;
    if (_ways.next(x, y, z, _way) && !_way.atGoal) {
      gx = _way.x;
      gz = _way.z;
      jump = _way.jump;
      length = _way.distance;
    }
    final dx = gx - x, dz = gz - z, d = rootOf(dx * dx + dz * dz);
    out
      ..[0] = d > 1e-6 ? dx / d : 0
      ..[1] = d > 1e-6 ? dz / d : 0
      ..[2] = jump;
    return math.max(d, length);
  }

  /// The half width of the camera.
  static const _camera = 0.25;

  @override
  double free(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    // No `??`, which would box the answer.
    final g = _thick;
    if (g == null) return 1;
    return g.sweep(
      ax,
      ay,
      az,
      bx,
      by,
      bz,
      _camera,
      _hit,
      mask: 1 << SpaceKind.solid,
    );
  }

  @override
  double clear(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) {
    // No `??`, which would box the answer.
    final g = _thick;
    if (g == null) return 1;
    return g.sweep(
      ax,
      ay,
      az,
      bx,
      by,
      bz,
      _camera,
      _hit,
      mask: SpaceKind.cover,
    );
  }

  @override
  bool veiled(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
  ) => _thin?.ray(ax, ay, az, bx, by, bz, _hit, mask: _any) ?? false;

  /// All that is before a view.
  static const _any = 1 << SpaceKind.solid | SpaceKind.cover;

  /// Whether a thing through which the camera goes is on the way from a to b. Its
  /// place is then in [out].
  bool thinOn(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
    Float64List out,
  ) {
    if (!veiled(ax, ay, az, bx, by, bz)) return false;
    out
      ..[0] = _hit.x
      ..[1] = _hit.y
      ..[2] = _hit.z;
    return true;
  }

  /// Whether blocks shut the player off, so that no way leads to him from where
  /// the enemies are.
  bool isShut = false;

  /// Whether a way leads from [x], [y], [z] to the place of [lead], as far as one
  /// knows. One outside of the limits comes in by itself.
  bool leads(double x, double y, double z) {
    final f = blocks.floors, p = f.at(x, y, z);
    if (p < 0 || _ways.goal < 0 || f.marks[p] & _only != _only) return true;
    return _ways.field[p] < SpaceWays.far;
  }

  /// Whether the fight goes on at [x], [y], [z], as the ground there is in its
  /// limits.
  bool holds(double x, double y, double z) {
    final f = blocks.floors, p = f.at(x, y, z, around: 0.8);
    return p >= 0 && f.marks[p] & _only == _only;
  }

  // alloc-cold: once per target
  @override
  Ground twin() => SpaceGround._(
    set,
    blocks,
    blocks.ways(only: _only),
    _only,
    _boxes,
    _thick,
    _thin,
  );

  // alloc-cold: once per snapshot
  /// The state of the ways, for [restore].
  List<double> get state => [_x, _z, ..._ways.state];

  // alloc-cold: once per restore
  void restore(List<double> state) {
    _x = state[0];
    _z = state[1];
    _ways.restore(state.sublist(2));
  }
}
