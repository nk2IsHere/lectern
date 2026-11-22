import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'frame_builder.dart';

double _f(double x) => ucrt.r32(x);

/// One shadow's place in the moment atlas: layer (-1 none), level (0 a
/// whole layer, 1 a quarter, 2 a sixteenth), its cells' bits in the layer's
/// 4 × 4 grid, its offset and scale in atlas UV and the frame it was last
/// asked for (0: not in the cache's list).
class AtlasCell {
  int layer = -1, level = 0, mask = 0, frame = 0;
  double offsetX = 0, offsetY = 0, scale = 0;

  /// The cell's side and position in texels.
  int side(int atlas) => ((atlas - ((1 << level) - 1) * 16) ~/ (1 << level));
}

/// The moment atlas's allocator, which keeps its cells across frames
/// (formats/s2/lighting.md "The shadow atlas"): each layer is a 4 × 4 grid
/// of cells; a shadow takes a level-sized block, the first free one by
/// layer, then row, then column; a shadow asked for again at its level
/// keeps its cell, and when none is free the least recently asked-for
/// shadows not asked for this frame are evicted (enough for the request,
/// at most twice it). [formats/s2/lighting.md]
class ShadowAtlas {
  ShadowAtlas({this.size = 1024, this.layers = 16})
    : _occupied = List.filled(layers, 0);
  final int size, layers;
  final List<int> _occupied;
  int _frame = 0;

  /// The cache's list, most recently asked-for first.
  final _recent = <AtlasCell>[];

  /// Each shadow's cell by owner (a light's name, a cascade's).
  final cells = <String, AtlasCell>{};

  /// Starts a frame: owners not alive any more give their cells back.
  void beginFrame(Set<String> alive) {
    _frame++;
    // Each owner's agent found once, and the cells walked without a copy
    // (perf: a list and a split per cell a frame).
    final dead = _dead..clear();
    for (final owner in cells.keys) {
      final agent = _agentOf[owner] ??= owner.split('#').first;
      if (!alive.contains(agent)) dead.add(owner);
    }
    for (var i = 0; i < dead.length; i++) {
      release(cells.remove(dead[i])!);
    }
  }

  final _dead = <String>[];
  final _agentOf = <String, String>{};

  AtlasCell cell(String owner) => cells[owner] ??= AtlasCell();

  /// The smallest level whose cell side is at least [resolution] texels
  /// (coarsest first, from level 2). [formats/s2/lighting.md]
  int levelFor(int resolution) {
    var level = 2;
    var side = (size - 0x30) >> 2;
    while (side < resolution && level > 0) {
      level--;
      side = (size - ((1 << level) - 1) * 16) ~/ (1 << level);
    }
    return level;
  }

  void _touch(AtlasCell c) {
    if (c.frame != 0) _recent.remove(c);
    c.frame = _frame;
    _recent.insert(0, c);
  }

  /// Gives [c]'s cells back.
  void release(AtlasCell c) {
    if (c.layer >= 0) _occupied[c.layer] &= ~c.mask;
    if (c.frame != 0) _recent.remove(c);
    c
      ..layer = -1
      ..mask = 0
      ..frame = 0
      ..offsetX = 0
      ..offsetY = 0
      ..scale = 0;
  }

  /// A cell of [level] for [c]: its side in texels, 0 when the atlas is
  /// full of shadows asked for this frame. [formats/s2/lighting.md]
  int allocate(AtlasCell c, int level) {
    final n = 1 << level;
    final side = (size - (n - 1) * 16) ~/ n;
    if (c.layer >= 0) {
      if (c.level == level) {
        _touch(c);
        return side;
      }
      release(c);
    }
    final span = 1 << (2 - level);
    var block = 0;
    for (var y = 0; y < span; y++) {
      for (var x = 0; x < span; x++) {
        block |= 1 << (y * 4 + x);
      }
    }
    final cellsNeeded = span * span;
    final inv = _f(1 / size);
    while (true) {
      for (var layer = 0; layer < layers; layer++) {
        for (var y = 0; y < n; y++) {
          for (var x = 0; x < n; x++) {
            final bits = block << (x * span + y * 4 * span);
            if (bits & _occupied[layer] != 0) continue;
            c
              ..layer = layer
              ..level = level
              ..mask = bits
              ..offsetX = _f(_f(((side + 16) * x).toDouble()) * inv)
              ..offsetY = _f(_f(((side + 16) * y).toDouble()) * inv)
              ..scale = _f(_f(side.toDouble()) * inv);
            _occupied[layer] |= bits;
            _touch(c);
            return side;
          }
        }
      }
      if (_evict(cellsNeeded, cellsNeeded * 2) < cellsNeeded) return 0;
    }
  }

  /// Frees the oldest shadows not asked for this frame until [most] cells
  /// are free or none are left; when fewer than [least] would come free,
  /// frees none. [formats/s2/lighting.md]
  int _evict(int least, int most) {
    final taken = <AtlasCell>[];
    var freed = 0;
    while (_recent.isNotEmpty && freed < most) {
      final oldest = _recent.last;
      if (oldest.frame >= _frame) break;
      _recent.removeLast();
      if (oldest.layer >= 0) freed += 1 << ((2 - oldest.level) * 2);
      taken.add(oldest);
    }
    if (freed < least) {
      _recent.addAll(taken.reversed);
      return 0;
    }
    for (final c in taken) {
      c.frame = 0;
      release(c);
    }
    return freed;
  }
}

final _atlases = Expando<ShadowAtlas>('s2 shadow atlas');

/// The builder's atlas, kept across its frames.
ShadowAtlas shadowAtlas(BuildFrame f) => _atlases[f.memory] ??= ShadowAtlas();

/// A local light's lit area: a point light's sphere 4πr², a spot's cone
/// base π(r·tan(θ/2))². [formats/s2/lighting.md]
double localShadowArea({
  required bool spot,
  required double radius,
  required double outerAngle,
}) {
  final r = _f(radius);
  if (spot) {
    final x = _f(ucrt.tanf(_f(_f(outerAngle) * 0.5)) * r);
    return _f(_f(x * ucrt.f32FromBits(0x40490fdb)) * x);
  }
  return _f(_f(r * ucrt.f32FromBits(0x41490fdb)) * r);
}

/// The resolution a local light's shadow asks for: the square root of its
/// lit area times 16, 32 or 64 by its Shadow Quality. [formats/s2/lighting.md]
int localShadowResolution({
  required bool spot,
  required double radius,
  required double outerAngle,
  required int quality,
}) {
  final area = localShadowArea(
    spot: spot,
    radius: radius,
    outerAngle: outerAngle,
  );
  final k = switch (quality) {
    0 => 16.0,
    1 => 32.0,
    2 => 64.0,
    _ => 0.0,
  };
  return _f(ucrt.sqrtf(area) * k).truncate();
}

/// A shadow's moment-blur filter radius: its softness times half its map's
/// side over the square root of the area the map covers (BufferShadow
/// clamps it to 4.5). [formats/s2/lighting.md]
double shadowFilterRadius(double softness, double area, double side) =>
    _f(_f(_f(_f(softness) * 0.5) * _f(side)) / ucrt.sqrtf(_f(area)));

/// The moment blur a filter radius draws with: Blur n weighs tap k by
/// saturate(radius + 0.5 − k) / (2 · radius), so the taps that weigh
/// anything reach ⌈radius − 0.5⌉ and the weights sum to 1 only from a radius
/// of 0.5; Minecraft2.exe takes Blur1–Blur4 for those taps, kept to 4, and
/// CS_EnvLightMakeEVSM_Blur0 (the moments as they are, in one dispatch) up
/// to 0.5 [ORACLE2 ep201 Treasure Room Intro: radius 4.5 draws Blur4, first
/// choice: 2.67 Blur3; ep203 Prison Maze, cs_welcomeToPrison_1 33.567 s:
/// the action light's 0.3625 draws Blur0]. Under 0.5 Blur1's centre tap
/// weighs more than 1 and its moments come out scaled, so a receiver in
/// front of everything in the map shades (Ep203's Warden); at 0 (Shadow
/// Softness 0: the sea temple's box lights and craft light) every weight is
/// NaN and the map empty.
int shadowBlur(double radius) =>
    radius > 0.5 ? (radius - 0.5).ceil().clamp(1, 4) : 0;

/// CS_EnvLightMakeEVSM_Blur0's groups for a map [side] wide: a texel a
/// thread, 256 threads a group along x.
List<int> unblurredGroups(int side) => switch (side) {
  1024 => const [4, 1024, 1],
  504 => const [2, 504, 1],
  _ => const [1, 244, 1],
};
