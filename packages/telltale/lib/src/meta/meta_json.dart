import 'dart:convert';
import 'dart:typed_data';

import '../hash/crc64.dart';
import 'codecs.dart' show EventEntry, EventValue;
import 'meta_file.dart';
import 'symbol_names.dart';
import 'value.dart';

Object? _num(double d) =>
    d.isNaN ? 'NaN' : (d.isInfinite ? (d > 0 ? 'Infinity' : '-Infinity') : d);

/// Lossless, typed, JSON-encodable rendering of a MetaValue tree.
Object? metaToJson(Object? v, {SymbolNames? names}) {
  Object? go(Object? x) {
    switch (x) {
      case null || bool() || int() || String():
        return x;
      case final double d:
        return _num(d);
      case final MetaSymbol s:
        return {
          r'$sym': hex64(s.crc),
          if (names?.nameOf(s.crc) != null) 'name': names!.nameOf(s.crc),
        };
      case final MetaHandle h:
        return {
          r'$handle': hex64(h.crc),
          if (names?.nameOf(h.crc) != null) 'file': names!.nameOf(h.crc),
        };
      case final MetaHandleBase h:
        return {
          r'$handle': hex64(h.crc),
          if (names?.nameOf(h.crc) != null) 'file': names!.nameOf(h.crc),
          if (h.crc != 0) 'typeCrc': hex64(h.typeCrc),
        };
      case final MetaF32Bits f:
        return {r'$f32bits': f.bits.toRadixString(16).padLeft(8, '0')};
      case final MetaRawString r:
        return {r'$rawString': latin1.decode(r.bytes)};
      case final MetaU64 u:
        return {r'$u64': hex64(u.value)};
      case final MetaMap m:
        return {
          r'$map': [
            for (final (k, val) in m.entries) [go(k), go(val)],
          ],
        };
      case final MetaPropertySet p:
        return {
          r'$type': 'PropertySet',
          'version': p.version,
          'flags': p.flags,
          'parents': [for (final c in p.parents) go(MetaHandle(c))],
          'props': [
            for (final g in p.groups)
              for (final (k, val) in g.entries)
                {
                  'type': g.typeName,
                  'key': go(MetaSymbol(k)),
                  'value': go(val),
                },
          ],
          if (p.embedded != null) 'embedded': go(p.embedded),
        };
      case final MetaObject o:
        return {
          r'$type': o.type,
          for (final e in o.fields.entries) e.key: go(e.value),
          if (o.extra.isNotEmpty)
            r'$extra': {for (final e in o.extra.entries) e.key: go(e.value)},
        };
      case final Uint8List b:
        return {r'$bytes': b.length};
      case final EventEntry e:
        return {
          'flags': e.flags,
          'key': go(e.key),
          'values': [for (final v in e.values) go(v)],
        };
      case final EventValue v:
        return {'kind': v.kind, 'value': go(v.value), 'level': v.level};
      case final List l:
        return [for (final e in l) go(e)];
      case final (Object?, Object?) r:
        return [go(r.$1), go(r.$2)];
      case final (Object?, Object?, Object?) r:
        return [go(r.$1), go(r.$2), go(r.$3)];
      default:
        return x.toString();
    }
  }

  return go(v);
}

/// Names for one file: [base] plus the file's own debug-section strings.
SymbolNames fileSymbolNames(MetaFile f, SymbolNames base) =>
    CompositeSymbolNames([base, MapSymbolNames(f.debugStrings ?? const [])]);

/// Whole-file JSON: an envelope with the container facts (version, class table,
/// section sizes, debug strings) plus the rendered root value.
Object? metaFileToJson(MetaFile f, {SymbolNames? names}) {
  final dbg = f.debugStrings;
  return {
    r'$file': {
      'version': f.header.version,
      'classes': [
        for (final c in f.header.classes)
          {
            'type': f.registry.typeNameOf(c.typeCrc),
            'typeCrc': hex64(c.typeCrc),
            'versionCrc': c.versionCrc.toRadixString(16).padLeft(8, '0'),
          },
      ],
      'debugSize': f.debug.length,
      'asyncSize': f.async.length,
      if (dbg != null && dbg.isNotEmpty) 'debugStrings': dbg,
    },
    'root': metaToJson(
      f.root,
      names: fileSymbolNames(f, names ?? MapSymbolNames(const [])),
    ),
  };
}
