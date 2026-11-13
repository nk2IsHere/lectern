import 'value.dart';

/// Every non-zero file reference in a value tree: `Handle<T>` / `HandleBase` name CRCs
/// and PropertySet parent props.
Set<int> handleCrcs(Object? value) => handleRefs(value).keys.toSet();

/// Like [handleCrcs], with each reference's object type CRC: a `HandleBase` carries
/// crc64 of its class name (e.g. `SoundEventData`); typed handles and parents give 0.
Map<int, int> handleRefs(Object? value) {
  final out = <int, int>{};
  void ref(int crc, int type) {
    if (crc == 0) return;
    if (type != 0 || !out.containsKey(crc)) out[crc] = type;
  }

  void visit(Object? v) {
    switch (v) {
      case final MetaHandle h:
        ref(h.crc, 0);
      case final MetaHandleBase h:
        ref(h.crc, h.typeCrc);
      case final MetaObject o:
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case final List l:
        l.forEach(visit);
      case final MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
      case final MetaPropertySet p:
        for (final c in p.parents) {
          ref(c, 0);
        }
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
