import 'package:mcsm_math/ucrt.dart' as ucrt;

import 'frame_builder.dart';

double _f(double x) => ucrt.r32(x);

/// One shadow's place in the moment atlas: layer (-1 none), level (0 a
/// whole layer, 1 a quarter, 2 a sixteenth), its cells' bits in the layer's
/// 4 × 4 grid, its offset and scale in atlas UV and the frame it was last
/// asked for (0: not in the cache's list).
class S2AtlasCell {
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
/// at most twice it). [EXE2 0x1401dfa50, 0x1401dfd30, 0x1401e0430,
/// 0x1401e02e0, 0x1401e01d0, 0x1401dfcb0]
class S2ShadowAtlas {
  S2ShadowAtlas({this.size = 1024, this.layers = 16})
    : _occupied = List.filled(layers, 0);
  final int size, layers;
  final List<int> _occupied;
  int _frame = 0;

  /// The cache's list, most recently asked-for first.
  final _recent = <S2AtlasCell>[];

  /// Each shadow's cell by owner (a light's name, a cascade's).
  final cells = <String, S2AtlasCell>{};

  /// Starts a frame: owners not alive any more give their cells back.
  void beginFrame(Set<String> alive) {
    _frame++;
    for (final owner in [...cells.keys]) {
      if (!alive.contains(owner.split('#').first)) {
        release(cells.remove(owner)!);
      }
    }
  }

  S2AtlasCell cell(String owner) => cells[owner] ??= S2AtlasCell();

  /// The smallest level whose cell side is at least [resolution] texels
  /// (coarsest first, from level 2). [EXE2 0x1401dfcb0]
  int levelFor(int resolution) {
    var level = 2;
    var side = (size - 0x30) >> 2;
    while (side < resolution && level > 0) {
      level--;
      side = (size - ((1 << level) - 1) * 16) ~/ (1 << level);
    }
    return level;
  }

  void _touch(S2AtlasCell c) {
    if (c.frame != 0) _recent.remove(c);
    c.frame = _frame;
    _recent.insert(0, c);
  }

  /// Gives [c]'s cells back.
  void release(S2AtlasCell c) {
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
  /// full of shadows asked for this frame. [EXE2 0x1401dfd30]
  int allocate(S2AtlasCell c, int level) {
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
  /// frees none. [EXE2 0x1401e0430]
  int _evict(int least, int most) {
    final taken = <S2AtlasCell>[];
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

final _atlases = Expando<S2ShadowAtlas>('s2 shadow atlas');

/// The builder's atlas, kept across its frames.
S2ShadowAtlas s2ShadowAtlas(S2Frame f) =>
    _atlases[f.memory] ??= S2ShadowAtlas();

/// A local light's lit area: a point light's sphere 4πr², a spot's cone
/// base π(r·tan(θ/2))². [EXE2 0x1403d72ad]
double s2LocalShadowArea({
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
/// lit area times 16, 32 or 64 by its Shadow Quality. [EXE2 0x1403d72ad,
/// 0x1404668c0]
int s2LocalShadowResolution({
  required bool spot,
  required double radius,
  required double outerAngle,
  required int quality,
}) {
  final area = s2LocalShadowArea(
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
/// clamps it to 4.5). [EXE2 0x14052d310]
double s2ShadowFilterRadius(double softness, double area, double side) =>
    _f(_f(_f(_f(softness) * 0.5) * _f(side)) / ucrt.sqrtf(_f(area)));

/// The moment blur a filter radius draws with: Blur1–Blur4, the radius
/// rounded up and kept to 4. [ORACLE2 ep201 Treasure Room Intro: radius 4.5
/// draws Blur4, first choice: 2.67 Blur3] [INF]
int s2ShadowBlur(double radius) => radius.ceil().clamp(1, 4);
