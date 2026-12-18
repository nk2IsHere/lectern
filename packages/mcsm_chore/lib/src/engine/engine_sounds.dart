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
    // A snapshot's restore leaves its roots without clocks until the next
    // values pass.
    final roots = _roots;
    for (var i = 0; i < roots.length; i++) {
      if (roots[i].clockEntity < 0) _bindRoot(roots[i]);
    }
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

  /// The updated bindings of the voice, sound and snapshot resources of
  /// [roots], chores that left since the controller pass, in the walk's
  /// order, root by root in the order of [roots]. The list is kept until the
  /// next call.
  List<ResourceBinding> soundBindingsOf(List<ChoreInst> roots) {
    final out = _sounds..clear();
    final gone = _letGo, order = _letGoOrder;
    for (var r = 0; r < roots.length; r++) {
      final from = out.length;
      for (var i = 0; i < gone.length; i++) {
        final b = gone[i];
        if (!b.updated ||
            !identical(ChoreEngine._rootOf(b.agentInst.inst), roots[r])) {
          continue;
        }
        // An insertion by walk order within the root.
        var k = out.length;
        out.add(b);
        while (k > from && _orderOf(out[k - 1]) > order[i]) {
          out[k] = out[k - 1];
          k--;
        }
        out[k] = b;
      }
    }
    return out;
  }

  double _orderOf(ResourceBinding b) {
    final gone = _letGo;
    for (var i = 0; i < gone.length; i++) {
      if (identical(gone[i], b)) return _letGoOrder[i];
    }
    return 0;
  }

  /// Notes [b], whose sound clock of walk order [order] is let go.
  void _noteLetGo(ResourceBinding b, double order) {
    final n = _letGo.length;
    if (n == _letGoOrder.length) {
      // alloc: more sound clocks let go in a frame than ever before
      _letGoOrder = Float64List(n * 2)..setAll(0, _letGoOrder);
    }
    _letGoOrder[n] = order;
    _letGo.add(b);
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
