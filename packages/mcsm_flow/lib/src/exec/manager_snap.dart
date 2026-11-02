// The dialog manager's snapshot state.
part of 'manager.dart';

extension DlgManagerSnap on DlgManager {
  /// A snapshot of the manager: its instances, the id generator, the
  /// callbacks, the dialog state, the rules' inactive names, the generator.
  void snapWrite(SnapWriter w) {
    if (_inUpdate) throw SnapError('a snapshot inside the dialog update');
    w
      ..map(_instances, w.int_, w.ref)
      ..int_(_nextId)
      ..list(_deferredStops, (s) {
        w.int_(s.$1);
        w.boolean(s.$2);
      })
      ..intOrNull(lastExchangeInstance);
    callbacks.snapWrite(w);
    state.snapWrite(w);
    w.strs(rules.inactive);
    final x = _xor;
    w.boolean(x != null);
    if (x != null) {
      w
        ..uint(x.x)
        ..uint(x.y)
        ..uint(x.z)
        ..uint(x.w);
    }
  }

  void snapRead(SnapReader r) {
    _instances.clear();
    final n = r.uint();
    for (var i = 0; i < n; i++) {
      final id = r.int_();
      _instances[id] = r.ref<DlgInstance>();
    }
    _nextId = r.int_();
    r.listInto(_deferredStops, () => (r.int_(), r.boolean()));
    lastExchangeInstance = r.intOrNull();
    callbacks.snapRead(r);
    state.snapRead(r);
    r.setInto(rules.inactive, r.str);
    if (r.boolean()) {
      final x = _xor!;
      x
        ..x = r.uint()
        ..y = r.uint()
        ..z = r.uint()
        ..w = r.uint();
    }
  }
}
