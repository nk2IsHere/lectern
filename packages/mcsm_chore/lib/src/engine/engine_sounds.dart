// The voice, sound and snapshot resources of the playing chores, from their
// clocks in the pose store.
part of 'engine.dart';

extension ChoreEngineSounds on ChoreEngine {
  /// The bindings of the voice, sound and snapshot resources of the playing
  /// chores whose clocks are bound and updated, in the order of a walk over
  /// the playing chores. The walk goes by root in play order, then by agent
  /// and resource, each nested chore's resources before the resource that
  /// holds it. A
  /// nested chore's resources count once its own resource is updated. The
  /// list is kept until the next call.
  List<ResourceBinding> soundBindings() {
    final out = _sounds..clear();
    final p = _posesOrNull;
    if (p == null) return out;
    final t = p.tables;
    if (!identical(t, _soundTables)) {
      _soundTables = t;
      // alloc: a store's first walk
      _soundQuery = Query(t.clock.store, all: [t.clock, t.soundClock]);
    }
    final q = _soundQuery!, clock = t.clock, sound = t.soundClock;
    var n = 0;
    final bound = _bindingOf;
    for (var id = q.first(); id >= 0; id = q.next()) {
      if (clock.flags(id) & clockUpdated == 0) continue;
      // A clock let go stays in the store until the next poses pass.
      if (id >= bound.length || bound[id] == null) continue;
      if (n == _soundKeys.length) _growSoundKeys();
      _soundKeys[n++] = sound.order(id).toInt() << 20 | id;
    }
    _sortKeys(n);
    final keys = _soundKeys;
    for (var i = 0; i < n; i++) {
      out.add(_bindingOf[keys[i] & 0xFFFFF]!);
    }
    return out;
  }

  void _growSoundKeys() {
    final n = _soundKeys.length * 2;
    // alloc: more sound clocks than any walk before
    _soundKeys = Int64List(n)..setAll(0, _soundKeys);
    // alloc: more sound clocks than any walk before
    _soundScratch = Int64List(n);
  }

  /// Sorts the first [n] keys ascending by a merge sort over the scratch.
  void _sortKeys(int n) {
    var a = _soundKeys, b = _soundScratch;
    for (var width = 1; width < n; width *= 2) {
      for (var lo = 0; lo < n; lo += 2 * width) {
        final mid = lo + width < n ? lo + width : n;
        final hi = lo + 2 * width < n ? lo + 2 * width : n;
        var i = lo, j = mid, k = lo;
        while (i < mid && j < hi) {
          b[k++] = a[i] <= a[j] ? a[i++] : a[j++];
        }
        while (i < mid) {
          b[k++] = a[i++];
        }
        while (j < hi) {
          b[k++] = a[j++];
        }
      }
      final s = a;
      a = b;
      b = s;
    }
    _soundKeys = a;
    _soundScratch = b;
  }
}
