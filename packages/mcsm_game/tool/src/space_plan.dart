// The drawing of a space from above for space_plan.dart.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_space/mcsm_space.dart';

/// A character of a scene with its place.
typedef ScenePerson = ({String name, List<double> at});

/// Returns the shown characters of the scene [scene] of [g].
List<ScenePerson> charactersOf(GameSession g, String scene) => [
  for (final a in RuntimeFrameSource(
    g.runtime,
    cameraView: () => null,
    scene: scene,
  ).agents)
    if (a.visible && a.bones != null && a.meshes.any((m) => m.startsWith('sk')))
      (name: a.name, at: [a.world[12], a.world[13], a.world[14]]),
];

/// The plan of a grid with the places that a walker reaches from one of them.
final class SpacePlan {
  SpacePlan(this.g, this.f, this.w, this.from, {required this.scale})
    : reached = w.reachedFrom(from),
      width = (g.nx * g.cell * scale).round(),
      height = (g.nz * g.cell * scale).round();
  final SpaceGrid g;
  final SpaceFloors f;
  final SpaceWays w;
  final int from, scale;
  final Uint8List reached;
  final int width, height;
  late final rgba = Uint8List(width * height * 4);

  void _pixel(int x, int y, int colour) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    final o = (x + width * y) * 4;
    rgba
      ..[o] = colour >> 16
      ..[o + 1] = colour >> 8 & 255
      ..[o + 2] = colour & 255
      ..[o + 3] = 255;
  }

  void _dot(double x, double z, double r, int colour) {
    final cx = (x - g.x0) * scale, cy = (z - g.z0) * scale, rr = r * scale;
    for (var j = (cy - rr).floor(); j <= cy + rr; j++) {
      for (var i = (cx - rr).floor(); i <= cx + rr; i++) {
        final d = (i - cx) * (i - cx) + (j - cy) * (j - cy);
        if (d <= rr * rr) _pixel(i, j, colour);
      }
    }
  }

  void _line(double x, double z, double tx, double tz, int colour) {
    final n = (math.max((tx - x).abs(), (tz - z).abs()) * scale).ceil();
    for (var i = 0; i <= n; i++) {
      final s = n == 0 ? 0.0 : i / n;
      final px = ((x + (tx - x) * s - g.x0) * scale).round();
      final py = ((z + (tz - z) * s - g.z0) * scale).round();
      _pixel(px, py, colour);
      _pixel(px + 1, py, colour);
      _pixel(px, py + 1, colour);
    }
  }

  static int _mix(int a, int b, double s) {
    int part(int shift) =>
        ((a >> shift & 255) * (1 - s) + (b >> shift & 255) * s).round();
    return part(16) << 16 | part(8) << 8 | part(0);
  }

  static const _wall = 0x3a3a44, _nothing = 0x101014, _low = 0x2f6d4a;
  static const _high = 0xd8e8a0, _apart = 0x6a6a72, _edge = 0xe08030;
  static const _lava = 0xd03018, _water = 0x3060c0;

  /// Draws the floors in green, brighter with their height, those that nobody
  /// reaches in grey, edges in orange, walls dark, the outline of the walk
  /// boxes white, characters as rings and the start in magenta.
  void draw({
    required WalkBoxes? boxes,
    required List<ScenePerson> people,
    required List<double> start,
  }) {
    final base = from < 0 ? start[1] : f.heights[from];
    final block = (f.spacing * scale).round();
    for (var c = 0; c < f.nx * f.nz; c++) {
      final (p, isReached) = _shown(c, base);
      final x = ((f.xOf(c) - g.x0 - f.spacing / 2) * scale).round();
      final y = ((f.zOf(c) - g.z0 - f.spacing / 2) * scale).round();
      for (var j = 0; j < block; j++) {
        for (var i = 0; i < block; i++) {
          final px = x + i, py = y + j;
          if (px < 0 || py < 0 || px >= width || py >= height) continue;
          _pixel(px, py, _colourOf(px, py, p, base, isReached: isReached));
        }
      }
    }
    if (boxes != null) {
      for (var t = 0; t < boxes.triCount; t++) {
        if (boxes.triBlocked(t)) continue;
        for (var k = 0; k < 3; k++) {
          final a = boxes.corner(t, k), b = boxes.corner(t, (k + 1) % 3);
          _line(a.x, a.z, b.x, b.z, 0xffffff);
        }
      }
    }
    for (final p in people) {
      if ((p.at[1] - base).abs() > 8) continue;
      _dot(p.at[0], p.at[2], 0.45, 0x000000);
      _dot(p.at[0], p.at[2], 0.33, 0x40c8ff);
    }
    _dot(start[0], start[2], 0.45, 0xff20ff);
  }

  /// The place of the column [c] that the plan shows, the reached one next to
  /// the height [base], else the next one.
  (int, bool) _shown(int c, double base) {
    var best = -1;
    var isReached = false;
    for (var p = f.first[c]; p < f.first[c + 1]; p++) {
      final r = reached[p] != 0;
      if (isReached && !r) continue;
      if (best < 0 ||
          r && !isReached ||
          (f.heights[p] - base).abs() < (f.heights[best] - base).abs()) {
        best = p;
        isReached = r;
      }
    }
    if (!isReached && best >= 0 && (f.heights[best] - base).abs() > 6) {
      return (-1, false);
    }
    return (best, isReached);
  }

  int _colourOf(int px, int py, int p, double base, {required bool isReached}) {
    final h = p < 0 ? base : f.heights[p];
    final x = g.x0 + (px + 0.5) / scale, z = g.z0 + (py + 0.5) / scale;
    // What stands on the floor up to a person's height.
    for (var y = h + 0.3; y < h + SpaceBody.tall; y += g.cell) {
      if ((SpaceKind.body >> g.kindAt(x, y, z)) & 1 != 0) {
        return switch (g.kindAt(x, y, z)) {
          SpaceKind.glass => 0x507888,
          SpaceKind.leaves => 0x3c5a30,
          _ => _wall,
        };
      }
    }
    if (p < 0) return _nothing;
    final marks = f.marks[p];
    var colour = isReached
        ? _mix(_low, _high, ((h - base) / 8 + 0.4).clamp(0, 1))
        : _apart;
    if (marks & PlaceMark.lava != 0) colour = _lava;
    if (marks & PlaceMark.water != 0) colour = _mix(colour, _water, 0.7);
    if (isReached && marks & PlaceMark.edge != 0) colour = _edge;
    return colour;
  }

  /// Returns the areas in square units that the plan compares. Each counts a
  /// column once.
  Map<String, Object?> report() {
    final each = f.spacing * f.spacing;
    var walk = 0, boxes = 0, both = 0, edges = 0, lava = 0, beside = 0;
    for (var c = 0; c < f.nx * f.nz; c++) {
      var isWalked = false, onBoxes = false, isBoth = false, isEdge = false;
      var inLava = false;
      for (var p = f.first[c]; p < f.first[c + 1]; p++) {
        final r = reached[p] != 0, b = f.marks[p] & PlaceMark.boxes != 0;
        isWalked |= r;
        onBoxes |= b;
        isBoth |= r && b;
        isEdge |= r && f.marks[p] & PlaceMark.edge != 0;
        inLava |= b && f.marks[p] & PlaceMark.lava != 0;
      }
      if (isWalked) walk++;
      if (onBoxes) boxes++;
      if (isBoth) both++;
      if (isEdge) edges++;
      if (inLava) lava++;
      if (isWalked && !isBoth) beside++;
    }
    return {
      'reached': walk * each,
      'of it at an edge': edges * each,
      'of it beside the walk boxes': beside * each,
      'in the walk boxes with a place': boxes * each,
      'of it reached': both * each,
      'of it in lava': lava * each,
    };
  }

  /// The share of the area of [boxes] in which a body has no place, and that in
  /// which it has one that nobody reaches.
  Map<String, Object?> compare(WalkBoxes boxes) {
    const step = 0.25;
    var all = 0, blocked = 0, none = 0, apart = 0;
    final seen = <int>{};
    for (var t = 0; t < boxes.triCount; t++) {
      if (boxes.triBlocked(t)) continue;
      final a = boxes.corner(t, 0), b = boxes.corner(t, 1);
      final c = boxes.corner(t, 2);
      final area = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x);
      if (area == 0) continue;
      final xs = [a.x, b.x, c.x], zs = [a.z, b.z, c.z];
      final lx = xs.reduce(math.min), hx = xs.reduce(math.max);
      final lz = zs.reduce(math.min), hz = zs.reduce(math.max);
      for (var z = (lz / step).ceil(); z * step <= hz; z++) {
        for (var x = (lx / step).ceil(); x * step <= hx; x++) {
          final px = x * step, pz = z * step;
          final v =
              ((px - a.x) * (c.z - a.z) - (pz - a.z) * (c.x - a.x)) / area;
          final u =
              ((b.x - a.x) * (pz - a.z) - (b.z - a.z) * (px - a.x)) / area;
          if (v < 0 || u < 0 || v + u > 1) continue;
          if (!seen.add(x * 100003 + z)) continue;
          if (px < g.x0 || pz < g.z0 || px > g.x1 || pz > g.z1) continue;
          all++;
          final y = a.y + (b.y - a.y) * v + (c.y - a.y) * u;
          if (g.groundAt(px, y + 0.6, pz, down: 1.4).isInfinite) {
            g.fits(px, y + 0.1, pz) ? none++ : blocked++;
          } else {
            final p = f.at(px, y, pz, around: 0.8);
            if (p < 0 || reached[p] == 0) apart++;
          }
        }
      }
    }
    String share(int n) =>
        '${(100 * n / math.max(1, all)).toStringAsFixed(1)} %';
    return {
      'the walk boxes': (all * step * step).round(),
      'of them in a wall': share(blocked),
      'of them without a ground': share(none),
      'of them out of reach': share(apart),
    };
  }
}
