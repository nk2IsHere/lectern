import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../assets.dart';

/// The reads of a sprite runs table, on any isolate that attached it.
final class RunTable {
  // alloc-cold: once per table and isolate
  RunTable(AssetTable table)
    : _offsets = table.offsets(0),
      _lengths = table.lengths(0),
      _runs = table.u32(0);

  final Uint32List _offsets, _lengths, _runs;

  /// The run of animation [i] of the sprite of [row], 1 for an index
  /// without one such as a fixed frame's.
  @pragma('vm:prefer-inline')
  int run(int row, int i) =>
      i >= 0 && i < _lengths[row] ? _runs[_offsets[row] + i] : 1;
}

/// The frame runs of the sprites that a store's emitters draw, in an asset
/// table of one row per sprite. Row 0 is no sprite and has no runs. A run
/// is its start × 65536 + its count.
final class SpriteRuns {
  // alloc-cold: once per store
  SpriteRuns() {
    _make(16, 256);
  }

  late AssetTable table;
  late RunTable runs;
  late Uint32List _runs;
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

  /// Tables made so far. A pool's workers attach the table of its start.
  int tables = 0;

  // alloc-cold: a sprite's first use
  int _place(SpriteDef sprite) {
    final runs = sprite.animations;
    var used = 0;
    for (final s in _sprites) {
      used += s.animations.length;
    }
    if (_sprites.length + 2 > _rows || used + runs.length > _records) {
      _old.add(table);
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
    runs = RunTable(table);
    _runs = table.u32(0);
    tables++;
    _rows = rows;
    _records = records;
  }

  /// Tables made before this one, which a pool's workers may still read
  /// until the store frees them ([freeOld]).
  // alloc: once per store
  final _old = <AssetTable>[];

  /// Frees the tables made before this one.
  void freeOld() {
    for (final t in _old) {
      t.close();
    }
    _old.clear();
  }

  /// Frees every table.
  void close() {
    freeOld();
    table.close();
  }
}
