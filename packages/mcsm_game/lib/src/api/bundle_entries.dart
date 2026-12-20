// A save bundle's entries with a count of their changes, which lets a save
// keep its index of the entries by Symbol from one save to the next.
import 'dart:collection';

import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/objects.dart' show symbolOfName;

/// A bundle's entries by name in insertion order. Every write, removal and
/// clear counts as a change.
class BundleEntries extends MapBase<String, PropSet> {
  /// The entries of [from] in its order.
  BundleEntries.of(Map<String, PropSet> from) {
    _m.addAll(from);
  }

  final _m = <String, PropSet>{};
  int _changes = 0;
  Map<int, String>? _index;
  int _indexAt = -1;

  // alloc-cold: a save, not a steady frame
  /// The first key of each Symbol among the keys, in a map that the caller
  /// may change. Keys that share a Symbol are listed once.
  Map<int, String> takeIndex() {
    final kept = _index;
    _index = null;
    if (kept != null && _indexAt == _changes) return kept;
    final out = <int, String>{};
    for (final k in _m.keys) {
      out.putIfAbsent(symbolOfName(k), () => k);
    }
    return out;
  }

  /// Gives back [index] of [takeIndex] for the next call, when it holds
  /// one key of each Symbol among the keys and the keys hold no other
  /// Symbol.
  void keepIndex(Map<int, String> index) {
    if (index.length != _m.length) return;
    _index = index;
    _indexAt = _changes;
  }

  @override
  PropSet? operator [](Object? key) => _m[key];

  @override
  void operator []=(String key, PropSet value) {
    _changes++;
    _m[key] = value;
  }

  @override
  PropSet? remove(Object? key) {
    _changes++;
    return _m.remove(key);
  }

  @override
  void clear() {
    _changes++;
    _m.clear();
  }

  @override
  // alloc: the plain map's view
  Iterable<String> get keys => _m.keys;
  @override
  // alloc: the plain map's view
  Iterable<PropSet> get values => _m.values;
  @override
  // alloc: the plain map's view
  Iterable<MapEntry<String, PropSet>> get entries => _m.entries;
  @override
  int get length => _m.length;
  @override
  bool get isEmpty => _m.isEmpty;
  @override
  bool get isNotEmpty => _m.isNotEmpty;
  @override
  bool containsKey(Object? key) => _m.containsKey(key);
  @override
  void forEach(void Function(String key, PropSet value) action) =>
      _m.forEach(action);
}
