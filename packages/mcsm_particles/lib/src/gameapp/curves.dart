import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart';

import '../assets.dart';

/// The samples of a curve row, 12 floats each.
const _samples = 1024;

/// The reads of a curve table, on any isolate that attached it.
final class CurveReader {
  // alloc-cold: once per table and isolate
  CurveReader(AssetTable table)
    : _offsets = table.offsets(0),
      _data = table.f32(0);

  final Uint32List _offsets;
  final Float32List _data;

  /// The 12 floats of row [row] at normalised life [t] (0 to 1), linear
  /// between samples, into [out] from [at], as [CurveAnimation.sample]
  /// takes them.
  @pragma('vm:prefer-inline')
  void sample(int row, double t, Float32List out, int at) {
    // t.clamp(0.0, 1.0) in num.clamp's order. NaN and above 1 give 1,
    // below 0 and -0.0 give 0.
    final u = t < 0 || (t == 0 && t.isNegative)
        ? 0.0
        : (t > 1 || t.isNaN ? 1.0 : t);
    final x = u * (_samples - 1);
    var k = x.floor();
    if (k > _samples - 2) k = _samples - 2;
    final f = x - k;
    final s = _data;
    final a0 = _offsets[row] + k * 12, b0 = a0 + 12;
    for (var i = 0; i < 12; i++) {
      final a = s[a0 + i], b = s[b0 + i];
      out[at + i] = a + (b - a) * f;
    }
  }
}

/// The curves of a store's emitters in an asset table of one row per curve
/// animation, its 1,024 samples of 12 floats in a pool. The animations of
/// one `.particle` take rows in a run, placed on the first use of its
/// curves.
final class CurveTable {
  // alloc-cold: once per store
  CurveTable() {
    _make(16, 16 * _samples);
  }

  late AssetTable table;
  late CurveReader reader;
  late Float32List _data;
  int _rows = 0, _records = 0, _used = 0;

  /// Tables made so far. A pool's workers attach the table of its start.
  int tables = 0;

  /// The first row of each curves placed.
  // alloc: once per store
  final _rowOf = Map<ParticleCurves, int>.identity();
  // alloc: once per store
  final _placed = <ParticleCurves>[];

  /// Tables made before this one, which a pool's workers may still read
  /// until the store frees them ([freeOld]).
  // alloc: once per store
  final _old = <AssetTable>[];

  /// The first row of [curves], placed on its first use. 0 for none or no
  /// animations, which take no rows.
  int rowOf(ParticleCurves? curves) {
    if (curves == null || curves.animations.isEmpty) return 0;
    return _rowOf[curves] ?? _place(curves);
  }

  // alloc-cold: the first use of a .particle's curves
  int _place(ParticleCurves curves) {
    final n = curves.animations.length;
    if (_used + n > _rows || (_used + n) * _samples > _records) {
      _old.add(table);
      final rows = 2 * (_used + n);
      _make(rows, rows * _samples);
      final placed = _used;
      _used = 0;
      for (final c in _placed) {
        _write(c);
      }
      assert(_used == placed);
    }
    _placed.add(curves);
    return _write(curves);
  }

  int _write(ParticleCurves curves) {
    final first = _used;
    _rowOf[curves] = first;
    for (final a in curves.animations) {
      final at = table.place(0, _used++, _samples);
      _data.setAll(at, a.samples);
    }
    return first;
  }

  // alloc-cold: a table with room for [rows] animations and [records] samples
  void _make(int rows, int records) {
    table = AssetTable.create(
      'particle curves',
      rows: rows,
      fields: const [FieldDef('samples', FieldType.f32, count: 12, pool: true)],
      pools: {'samples': records},
    );
    reader = CurveReader(table);
    _data = table.f32(0);
    _rows = rows;
    _records = records;
    tables++;
  }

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
