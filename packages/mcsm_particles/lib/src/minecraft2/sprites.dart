import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../assets.dart';

/// The frame runs of the sprites that a store's emitters draw, in an asset
/// table of one row per sprite. Row 0 is no sprite and has no runs. A run
/// is its start × 65536 + its count.
final class SpriteRuns {
  // alloc-cold: once per store
  SpriteRuns() {
    _make(16, 256);
  }

  late AssetTable table;
  late Uint32List _offsets, _lengths, _runs;
  int _rows = 0, _records = 0;

  /// The row of each sprite placed, in the order placed from row 1.
  // alloc: once per store
  final _rowOf = Map<SpriteDef, int>.identity();
  // alloc: once per store
  final _sprites = <SpriteDef>[];

  /// The row of [sprite], placed on its first use. 0 for none.
  int rowOf(SpriteDef? sprite) {
    if (sprite == null) return 0;
    return _rowOf[sprite] ?? _place(sprite);
  }

  /// The run of animation [i] of the sprite of [row], 1 for an index
  /// without one such as a fixed frame's.
  @pragma('vm:prefer-inline')
  int run(int row, int i) =>
      i >= 0 && i < _lengths[row] ? _runs[_offsets[row] + i] : 1;

  // alloc-cold: a sprite's first use
  int _place(SpriteDef sprite) {
    final runs = sprite.animations;
    var used = 0;
    for (final s in _sprites) {
      used += s.animations.length;
    }
    if (_sprites.length + 2 > _rows || used + runs.length > _records) {
      table.close();
      _make(2 * (_sprites.length + 2), 2 * (used + runs.length) + 16);
      for (final s in _sprites) {
        _write(_rowOf[s]!, s);
      }
    }
    _sprites.add(sprite);
    final row = _sprites.length;
    _rowOf[sprite] = row;
    _write(row, sprite);
    return row;
  }

  void _write(int row, SpriteDef sprite) {
    final runs = sprite.animations;
    final at = table.place(0, row, runs.length);
    for (var i = 0; i < runs.length; i++) {
      _runs[at + i] = runs[i].start * 65536 + runs[i].count;
    }
  }

  // alloc-cold: a table with room for [rows] sprites and [records] runs
  void _make(int rows, int records) {
    table = AssetTable.create(
      'particle sprites',
      rows: rows,
      fields: const [FieldDef('runs', FieldType.u32, pool: true)],
      pools: {'runs': records},
    );
    _offsets = table.offsets(0);
    _lengths = table.lengths(0);
    _runs = table.u32(0);
    _rows = rows;
    _records = records;
  }

  /// Frees the table.
  void close() => table.close();
}
