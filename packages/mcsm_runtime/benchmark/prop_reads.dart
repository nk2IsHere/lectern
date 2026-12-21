// Times the own-key reads of the property sets. The records of the props
// store are read against the Dart map that they replaced (`_KeyMap`), over
// sets and reads that follow the census of the property sets plan ("The
// census" and "The reads"). AOT code is timed with an executable from
// `dart compile exe benchmark/prop_reads.dart -o prop_reads`.
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_runtime/src/props/props.g.dart';
import 'package:prismarine_ecs/prismarine_ecs.dart';

/// A window of the census with its sets, the keys a set at p50, p90, p99 and
/// the most and its distinct keys.
typedef Window = (String, int, List<int>, int);

const _windows = <Window>[
  ('Beacon Town', 14771, [2, 14, 47, 1635], 7442),
  ('Fred Town', 27468, [0, 14, 21, 270], 2827),
];

/// A value, as the sets hold one.
final class Value {
  Value(this.v);
  final int v;
}

int _hash(int crc) => (crc ^ (crc >>> 29) ^ (crc >>> 47)) & 0x3fffffff;

/// `_KeyMap`'s lookup and write as they were before the records.
final class MapKeys {
  var _keys = Int64List(8);
  var _values = List<Value?>.filled(8, null);
  int _used = 0;
  var _index = Int32List(16);

  @pragma('vm:prefer-inline')
  Value? keyValue(int crc) {
    final i = _find(crc);
    return i < 0 ? null : _values[i];
  }

  @pragma('vm:prefer-inline')
  int _find(int crc) {
    final index = _index, keys = _keys;
    final mask = index.length - 1;
    var slot = _hash(crc) & mask;
    while (true) {
      final e = index[slot];
      if (e == 0) return -1;
      if (keys[e - 1] == crc) return e - 1;
      slot = (slot + 1) & mask;
    }
  }

  void keyPut(int crc, Value v) {
    final i = _find(crc);
    if (i >= 0 && _values[i] != null) {
      _values[i] = v;
      return;
    }
    if (_used == _keys.length) _grow();
    final e = _used++;
    _keys[e] = crc;
    _values[e] = v;
    final index = _index, mask = index.length - 1;
    var slot = _hash(crc) & mask;
    while (index[slot] != 0) {
      slot = (slot + 1) & mask;
    }
    index[slot] = e + 1;
  }

  void _grow() {
    final n = _keys.length * 2;
    _keys = Int64List(n)..setRange(0, _used, _keys);
    _values = List<Value?>.filled(n, null)..setRange(0, _used, _values);
    _index = Int32List(n * 2);
    final mask = n * 2 - 1;
    for (var e = 0; e < _used; e++) {
      var slot = _hash(_keys[e]) & mask;
      while (_index[slot] != 0) {
        slot = (slot + 1) & mask;
      }
      _index[slot] = e + 1;
    }
  }
}

final class MapSet {
  final keys = MapKeys();
}

/// The store's views and the Dart table of the values.
final class Rows {
  Rows(int sets, int records) {
    w = FrameWriter.create(
      propsSchema,
      capacity: sets + 1,
      pools: {
        'PropRecords.crc': records,
        'PropRecords.info': records,
        'PropRecords.words': records,
        'PropIndex.entries': records * 2 + 1,
        'PropParents.ids': 0,
        'PropFound.crc': 0,
        'PropFound.owner': 0,
        'PropFound.hash': 0,
      },
      slots: 2,
    );
    t = PropsTables(w);
    w.begin(1);
    values = List<Value?>.filled(records, null);
    // The empty index of a set without keys has one slot with 0.
    final e = w.spawn();
    t.propIndex
      ..add(e)
      ..resizeEntries(e, 1);
    empty = t.propIndex.entriesOffset(e);
    bind();
  }

  late final FrameWriter w;
  late final PropsTables t;
  late List<Value?> values;
  late int empty;
  int gen = 0;

  /// The bound slot's crcs as int64 and its index.
  Int64List crc = Int64List(0);
  Int32List index = Int32List(0);

  void bind() {
    final c = t.propRecords.crcData;
    crc = c.buffer.asInt64List(c.offsetInBytes, c.length >> 1);
    index = t.propIndex.entriesData;
  }
}

final class RowSet {
  RowSet(this.rows) : _idx = rows.empty;
  final Rows rows;
  int _rec = 0, _idx, _mask = 0, _gen = 0;

  /// Reads as `PropSet` does. The store's generation is checked, the record
  /// is found by the crc as one int64 and its value is read in the probe.
  @pragma('vm:prefer-inline')
  Value? own(int crc) {
    final r = rows;
    if (_gen != r.gen) _sync();
    final index = r.index, crcs = r.crc;
    final base = _idx, mask = _mask, rec = _rec;
    var slot = _hash(crc) & mask;
    while (true) {
      final e = index[base + slot];
      if (e == 0) return null;
      if (crcs[rec + e - 1] == crc) return r.values[rec + e - 1];
      slot = (slot + 1) & mask;
    }
  }

  void _sync() => _gen = rows.gen;

  /// Fills the set with [keys], in a range of twice the next power of two
  /// as the map's growth gives.
  void fill(List<int> keys, List<Value> vals) {
    if (keys.isEmpty) return;
    final r = rows, t = r.t, w = r.w;
    var cap = 8;
    while (cap < keys.length) {
      cap *= 2;
    }
    final id = w.spawn();
    t.propRecords
      ..add(id)
      ..resizeCrc(id, cap)
      ..resizeInfo(id, cap);
    t.propIndex
      ..add(id)
      ..resizeEntries(id, cap * 2);
    _rec = t.propRecords.crcOffset(id) >> 1;
    _idx = t.propIndex.entriesOffset(id);
    _mask = cap * 2 - 1;
    for (var i = 0; i < keys.length; i++) {
      final crc = keys[i];
      t.propRecords
        ..setCrc(id, i, 0, crc & 0xFFFFFFFF)
        ..setCrc(id, i, 1, crc >>> 32)
        ..setInfo(id, i, 0, 1);
      r.values[_rec + i] = vals[i];
      var slot = _hash(crc) & _mask;
      while (t.propIndex.entries(id, slot) != 0) {
        slot = (slot + 1) & _mask;
      }
      t.propIndex.setEntries(id, slot, i + 1);
    }
  }
}

/// The census's keys a set, drawn between its percentiles, more of them
/// near the lower one of each band.
int _size(Random rnd, List<int> p) {
  final u = rnd.nextDouble();
  int band(int a, int b, double f, int k) =>
      (a + (b - a) * pow(f, k).toDouble()).round();
  if (u < 0.5) return band(0, p[0], u / 0.5, 1);
  if (u < 0.9) return band(p[0], p[1], (u - 0.5) / 0.4, 2);
  if (u < 0.99) return band(p[1], p[2], (u - 0.9) / 0.09, 2);
  return band(p[2], p[3], (u - 0.99) / 0.01, 10);
}

void main() {
  for (final (name, nSets, pct, distinct) in _windows) {
    final rnd = Random(17);
    final pool = [
      for (var i = 0; i < distinct; i++)
        (rnd.nextInt(1 << 32) << 32) | rnd.nextInt(1 << 32),
    ];
    final sizes = [for (var i = 0; i < nSets; i++) _size(rnd, pct)];
    final total = sizes.fold(0, (a, b) => a + b);
    final setKeys = <List<int>>[];
    for (final n in sizes) {
      final s = <int>{};
      // A set larger than the distinct keys draws new ones.
      while (s.length < n) {
        s.add(
          s.length < distinct ~/ 2
              ? pool[rnd.nextInt(distinct)]
              : rnd.nextInt(1 << 62),
        );
      }
      setKeys.add(s.toList());
    }
    final maps = <MapSet>[];
    final rows = Rows(nSets, total * 2 + 64);
    final rsets = <RowSet>[];
    for (final ks in setKeys) {
      final vals = [for (final k in ks) Value(k)];
      final m = MapSet();
      for (var i = 0; i < ks.length; i++) {
        m.keys.keyPut(ks[i], vals[i]);
      }
      maps.add(m);
      rsets.add(RowSet(rows)..fill(ks, vals));
    }
    rows.bind();
    print('$name: $nSets sets, $total keys');
    // The reads are spread over every set, or hot over 1,000 sets in the
    // caches as a walk over the agents reads them.
    for (final (hot, hit) in [
      for (final h in [false, true])
        for (final r in [0.95, 0.7, 0.3]) (h, r),
    ]) {
      // A frame of 1,000,000 reads of a set and a key. The key is one of the
      // set's own at the hit rate, else one of the window's keys that the set
      // may lack.
      const n = 1000000;
      final si = Int32List(n), ks = Int64List(n);
      for (var i = 0; i < n; i++) {
        final span = hot ? 1000 : nSets;
        var s = rnd.nextInt(span);
        if (rnd.nextDouble() < hit) {
          while (setKeys[s].isEmpty) {
            s = rnd.nextInt(span);
          }
          ks[i] = setKeys[s][rnd.nextInt(setKeys[s].length)];
        } else {
          ks[i] = pool[rnd.nextInt(distinct)];
        }
        si[i] = s;
      }
      final times = <String, List<double>>{'map': [], 'rows': []};
      var check = 0;
      for (var round = 0; round < 15; round++) {
        for (final kind in times.keys) {
          final sw = Stopwatch()..start();
          var found = 0;
          switch (kind) {
            case 'map':
              for (var i = 0; i < n; i++) {
                if (maps[si[i]].keys.keyValue(ks[i]) != null) found++;
              }
            default:
              for (var i = 0; i < n; i++) {
                if (rsets[si[i]].own(ks[i]) != null) found++;
              }
          }
          sw.stop();
          if (round == 0 && kind == 'map') check = found;
          if (found != check) {
            throw StateError('$kind found $found, not $check');
          }
          times[kind]!.add(sw.elapsedMicroseconds * 1000 / n);
        }
      }
      final out = [
        for (final MapEntry(:key, :value) in times.entries)
          '$key ${(value..sort())[value.length ~/ 2].toStringAsFixed(2)} '
              '(least ${value.first.toStringAsFixed(2)})',
      ];
      print(
        '  ${hot ? 'hot' : 'spread'}, hit ${(hit * 100).round()} % (found $check): ns a read, '
        'median of 15: ${out.join(', ')}',
      );
    }
  }
}
