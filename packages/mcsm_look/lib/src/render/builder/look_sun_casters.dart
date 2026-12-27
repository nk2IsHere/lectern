part of 'look_passes.dart';

/// The sets of a frame that the light of a look draws into its maps, in the
/// order of the agents.
final class _SunCasters {
  final sets = KeptList<_ShadowSet>();

  /// The sphere of each set in the scene, its middle and its radius.
  var spheres = Float64List(4 * 256);

  /// [still] for a set whose agent rests, [idle] for one of a character that
  /// rests and 0 for one that moves. A character rests for a few frames only,
  /// thus its sets are never among those that a map keeps. [away] is for one of
  /// either kind whose shadow from the sun does not fall into the view. [slides]
  /// is for a part of the place that moves, such as the trees of a set that
  /// scrolls past, and [giant] for a part of a character of that size, such as
  /// the storm. Their shadows reach beyond the near map.
  var rests = Uint8List(256);
  static const still = 1, idle = 2, away = 3, slides = 4, giant = 5;

  /// The least radius of such a part in units.
  static const _partFrom = 3.0;

  /// The matrix of the agent being listed. The matrices of the agents are
  /// lists of several classes, of which each read would box its value.
  final _world = Float32List(16);

  /// Lists the sets of [agents] for the view with the frustum [planes] and the
  /// sun in the direction [toward].
  void gather(List<_ShadowAgent> agents, Float64List planes, Vector3 toward) {
    sets.clear();
    final w = _world;
    for (var ai = 0; ai < agents.length; ai++) {
      final a = agents[ai], own = a.sets, reach = a.reach;
      w.setAll(0, a.world!);
      final corners = a.corners;
      final shows = corners == null || shadowInView(planes, corners, toward);
      for (var si = 0; si < own.length; si++) {
        final set = own[si];
        if (!set.castsSun) continue;
        final n = sets.length, at = 4 * n;
        if (n == rests.length) _grow();
        sets.add(set);
        final large = set.tt.sphereRadius * reach >= _partFrom;
        rests[n] = a.rests && !set.person
            ? still
            : !shows
            ? away
            : large
            ? (set.person ? giant : slides)
            : a.rests
            ? idle
            : 0;
        final c = set.tt.sphereCenter, s = spheres;
        s[at] = c.x * w[0] + c.y * w[4] + c.z * w[8] + w[12];
        s[at + 1] = c.x * w[1] + c.y * w[5] + c.z * w[9] + w[13];
        s[at + 2] = c.x * w[2] + c.y * w[6] + c.z * w[10] + w[14];
        s[at + 3] = set.tt.sphereRadius * reach;
      }
    }
  }

  /// Returns true when the sphere at the float [at] of [s] is in the square of a
  /// map with the clip space [m]. [r] is its radius as a share of half of the
  /// map.
  static bool isIn(Float32List m, Float64List s, int at, double r) {
    final x = s[at], y = s[at + 1], z = -s[at + 2], most = 1 + r;
    final u = m[0] * x + m[4] * y + m[8] * z + m[12];
    if (u > most || u < -most) return false;
    final v = m[1] * x + m[5] * y + m[9] * z + m[13];
    return v <= most && v >= -most;
  }

  // alloc-cold: more sets than in any frame before.
  void _grow() {
    spheres = Float64List(2 * spheres.length)..setAll(0, spheres);
    rests = Uint8List(2 * rests.length)..setAll(0, rests);
  }
}

/// One map of a light with its draws, kept from frame to frame.
final class _SunMap {
  /// With [place] the map lies where that one does.
  _SunMap([this.turn = 0, _SunMap? place])
    : toNdc = place?.toNdc ?? Matrix4.zero(),
      eye = place?.eye ?? Vector3.zero();

  /// The frame of every [_sunRests] in which a kept map is drawn again, another
  /// one for each map. It tells the one of [_sunSpread] too.
  final int turn;

  final Matrix4 toNdc;
  final Vector3 eye;
  final draws = KeptList<DrawPlan>();
  final onces = KeptList<_DrawOnce>();

  /// The sets of this frame that the map holds.
  final casters = KeptList<_ShadowSet>();

  /// The draws of the sets that the map holds.
  final sets = <DrawPlan>[];

  /// The frames since [sets] or the place of the map changed.
  int age = 0;
  List<Attachment>? colors;
  Attachment? depth;

  /// True while the sets listed so far are those of the last frame.
  bool _same = false;

  /// Starts a frame's list of sets.
  void begin() {
    casters.clear();
    _same = true;
  }

  /// Adds [set] to the frame's list. One that [moves] makes the map new.
  void take(_ShadowSet set, {bool moves = false}) {
    if (moves) _same = false;
    final n = casters.length, draw = set.draw;
    casters.add(set);
    if (n == sets.length) {
      // alloc: a set more than before
      sets.add(draw);
      _same = false;
    } else if (!identical(sets[n], draw)) {
      if (!_sameShape(sets[n], draw)) _same = false;
      sets[n] = draw;
    }
  }

  /// Ends the list of the frame [frame]. [holds] is true when nothing but the
  /// sets can have changed the map. Returns true when the map must be drawn.
  bool end(int frame, {required bool holds}) {
    final n = casters.length;
    if (n != sets.length) {
      sets.length = n;
      _same = false;
    }
    age = holds && _same ? age + 1 : 0;
    return age < _sunAgain ||
        age == _sunAgain + turn % _sunSpread ||
        frame % _sunRests == turn ||
        LookPasses.wholePlans;
  }

  /// Returns true when [a] and [b] draw the same triangles of the same thing.
  /// Water has a new draw for each step of its texture.
  static bool _sameShape(DrawPlan a, DrawPlan b) {
    final g = a.geometry, h = b.geometry;
    return a.label == b.label &&
        g is DrawMeshGeometry &&
        h is DrawMeshGeometry &&
        g.mesh == h.mesh &&
        g.firstIndex == h.firstIndex &&
        g.indexCount == h.indexCount;
  }
}

extension _TtSunCasters on LookPasses {
  /// Fills the draws of [map], which has the number [i] among the maps of the
  /// view and [size] texels a side, with [casters].
  void _drawCasters(
    _SunMap map,
    KeptList<_ShadowSet> casters,
    int i,
    int size,
  ) {
    final draws = map.draws..clear(), onces = map.onces..clear();
    for (var c = 0; c < casters.length; c++) {
      final m = _casterDraw(
        casters[c],
        i,
        0,
        0,
        map.toNdc,
        map.eye,
        size: size,
      );
      draws.add(m.draw!);
      onces.add(m.once = _onceKept(m.draw!, m.once));
    }
  }

  /// Lists the sets of [from] for the maps of the cube [s] around [lamp]. Each
  /// face has a map for the sets that rest and one for the characters and what
  /// moves. Bit f
  /// of [open] is set when the face f has maps. The light ends at [reach].
  void _listFaces(
    List<_SunMap> faces,
    int s,
    _Lamp lamp,
    int open,
    double reach,
    _SunCasters from,
  ) {
    final first = s * _lampFaces;
    for (var f = 0; f < _lampFaces; f++) {
      if ((open >> f) & 1 == 0) continue;
      faces[first + f].begin();
      faces[first + f + _stillLayers].begin();
    }
    final q = lamp.place, qx = q[0], qy = q[1], qz = q[2];
    final sets = from.sets, at = from.spheres, rests = from.rests;
    for (var i = 0; i < sets.length; i++) {
      final x = at[4 * i] - qx, y = at[4 * i + 1] - qy, z = at[4 * i + 2] - qz;
      final r = at[4 * i + 3], slack = r * 1.42;
      // A set that is farther away along any axis is in no face.
      final most = (reach + r + slack) * 1.001;
      if (x > most || y > most || z > most) continue;
      if (x < -most || y < -most || z < -most) continue;
      final ax = x.abs() - slack, ay = y.abs() - slack, az = z.abs() - slack;
      var seen = 0;
      if (_meets(x, ay, az, r, reach)) seen |= 1;
      if (_meets(-x, ay, az, r, reach)) seen |= 2;
      if (_meets(y, az, ax, r, reach)) seen |= 4;
      if (_meets(-y, az, ax, r, reach)) seen |= 8;
      if (_meets(z, ax, ay, r, reach)) seen |= 16;
      if (_meets(-z, ax, ay, r, reach)) seen |= 32;
      seen &= open;
      if (seen == 0) continue;
      final set = sets[i];
      final layers = rests[i] == _SunCasters.still
          ? first
          : first + _stillLayers;
      for (var f = 0; f < _lampFaces; f++) {
        if ((seen >> f) & 1 != 0) faces[layers + f].take(set);
      }
    }
  }

  /// Returns true when a sphere of radius [r] is in a face. Its middle is
  /// [ahead] along the axis of the face. [u] and [v] are the distances to the
  /// sphere along the other two axes.
  @pragma('vm:prefer-inline')
  static bool _meets(
    double ahead,
    double u,
    double v,
    double r,
    double reach,
  ) => !(ahead < -r || ahead - r > reach) && !(u > ahead || v > ahead);
}
