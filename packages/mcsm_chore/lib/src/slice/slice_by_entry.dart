// Values kept per manifest entry, found by the entry's index.
part of 'slice_index.dart';

/// Values by manifest entry. [map] keeps the order in which they came, which
/// a snapshot writes. A lookup reads a list by [SliceAgent.index]. Call
/// [mapRead] after filling [map] another way.
final class ByEntry<T extends Object> {
  /// The values in the order in which they came.
  final map = Map<SliceAgent, T>.identity();
  final _at = <T?>[];
  bool _stale = false;

  @pragma('vm:prefer-inline')
  T? operator [](SliceAgent a) {
    if (_stale) _index();
    final i = a.index;
    if (i < 0) return map[a];
    return i < _at.length ? _at[i] : null;
  }

  void operator []=(SliceAgent a, T value) {
    map[a] = value;
    final i = a.index;
    if (i < 0) return;
    if (_stale) _index();
    if (i >= _at.length) _at.length = i + 1 + (i >> 1);
    _at[i] = value;
  }

  /// Takes [map] as filled by a snapshot read.
  void mapRead() => _stale = true;

  // alloc-cold: once after a snapshot read.
  void _index() {
    _stale = false;
    var n = 0;
    for (final a in map.keys) {
      if (a.index >= n) n = a.index + 1;
    }
    _at
      ..clear()
      ..length = n;
    map.forEach((a, v) {
      final i = a.index;
      if (i >= 0) _at[i] = v;
    });
  }
}
