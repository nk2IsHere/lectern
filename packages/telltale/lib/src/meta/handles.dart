import 'value.dart';

/// Every non-zero file reference in a value tree: `Handle<T>` / `HandleBase` name CRCs
/// and PropertySet parent props.
Set<int> handleCrcs(Object? value) {
  final out = <int>{};
  void visit(Object? v) {
    switch (v) {
      case MetaHandle h:
        if (h.crc != 0) out.add(h.crc);
      case MetaHandleBase h:
        if (h.crc != 0) out.add(h.crc);
      case MetaObject o:
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case List l:
        l.forEach(visit);
      case MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
      case MetaPropertySet p:
        out.addAll(p.parents.where((c) => c != 0));
        for (final g in p.groups) {
          for (final (_, val) in g.entries) {
            visit(val);
          }
        }
        visit(p.embedded);
    }
  }

  visit(value);
  return out;
}
