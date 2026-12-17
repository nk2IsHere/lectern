// A check that the rows of the named sets hold what their Dart objects do.
part of 'property_store.dart';

extension PropStoreCheck on PropertyStore {
  /// The first named set whose rows differ from its Dart objects, as text,
  /// or null: a value of a form other than the object form against its
  /// words, the parents against the parent entities and the write target
  /// against its entity. A test checks the rows of the bound slot with it.
  String? checkRows() {
    final r = _rows;
    for (final s in _sets.values) {
      if (s == null) continue;
      if (s._gen != r.gen) s._sync();
      for (var i = 0; i < s._used; i++) {
        final v = s._valueAt(i);
        if (v == null) continue;
        final form = r.info[s._inf + i * _infoWords + 3];
        if (form == _formObject) continue;
        final at = s._wrd + i * _wordsPer;
        final back = _decodeWords(
          form,
          r.wordBits,
          r.wordFloats,
          at,
          r.strings,
        );
        if (!_sameValue(back, v.value)) {
          return '${s.name}: key ${s._crcAt(i)} has ${v.value}, its words '
              'give $back';
        }
      }
      final n = r.parentCount(s._e), at = r.parentsOf(s._e);
      if (n != s.parents.length) {
        return '${s.name}: ${s.parents.length} parents, $n in its row';
      }
      for (var i = 0; i < n; i++) {
        if (r.parentIds[at + i] != s.parents[i]._e) {
          return '${s.name}: parent $i is ${s.parents[i].name}, entity '
              '${r.parentIds[at + i]} in its row';
        }
      }
      final t = s._writeTarget;
      if (r._t.props.target(s._e) != (t == null ? 0 : t._e + 1)) {
        return '${s.name}: write target ${t?.name}, entity '
            '${r._t.props.target(s._e) - 1} in its row';
      }
    }
    return null;
  }
}
