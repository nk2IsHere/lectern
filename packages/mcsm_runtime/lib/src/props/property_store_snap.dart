// The property store's snapshot state.
part of 'property_store.dart';

extension PropertyStoreSnap on PropertyStore {
  /// A snapshot of the store: every set by key (in order, missing
  /// resources too), the sets nothing names that something holds come
  /// with their references; the clocks, the watched keys and what they
  /// recorded, the pending callback queue and the embedded parents.
  void snapWrite(SnapWriter w) {
    w.int_(_ids);
    w.map(_sets, w.str, w.ref);
    w
      ..int_(counter)
      ..int_(clock)
      ..int_(structClock)
      ..int_(sharedStructClock)
      ..iter(_structLeaves, w.ref)
      ..map(_watched, w.int_, w.ref)
      ..iter(_setsOf, w.int_)
      ..map(_watchedSets, w.int_, (v) => w.iter(v, w.ref))
      ..iter(_pending, w.ref)
      ..iter(_queued, w.ref)
      ..map(embeddedParent, w.ref, w.ref);
  }

  void snapRead(SnapReader r) {
    PropSet._snapReads++;
    _keyMarks?.markAll();
    _ids = r.int_();
    // Read aside first: a set made while reading finds the fresh one by
    // its key in [_sets].
    final sets = r.map(r.str, r.ref<PropSet?>);
    _sets
      ..clear()
      ..addAll(sets);
    counter = r.int_();
    clock = r.int_();
    structClock = r.int_();
    sharedStructClock = r.int_();
    r.setInto(_structLeaves, r.ref<PropSet>);
    r.mapInto(_watched, r.int_, r.ref<KeyClock>);
    r.setInto(_setsOf, r.int_);
    r.mapInto(
      _watchedSets,
      r.int_,
      () => Set<PropSet>.identity()..addAll(r.list(r.ref<PropSet>)),
    );
    _pending
      ..clear()
      ..addAll(r.list(r.ref<PropSet>));
    r.setInto(_queued, r.ref<PropSet>);
    r.mapInto(embeddedParent, r.ref<Map>, r.ref<Map>);
    _tracking = false;
    _dirty.clear();
    _byId.clear();
  }

  /// Marks every named set's children so far as the session's construction
  /// made them ([PropSet.snapChildrenBase]); call when it is built.
  void snapMarkBase() {
    for (final s in _sets.values) {
      if (s != null) s.snapChildrenBase = s._children.length;
    }
  }

  /// A key clock a snapshot's restore makes.
  KeyClock snapKeyClock() => KeyClock._();

  /// The set the fresh store holds under [key] (a snapshot's restore
  /// reuses it, as other fresh objects may hold it), or a new one.
  PropSet snapSet(String name, int id, String? key) {
    final have = key == null ? null : _sets[key];
    if (have != null) {
      if (have.name != name) throw SnapError('set $key is not $name');
      return have..id = id;
    }
    return PropSet._snap(this, name, id, key);
  }
}
