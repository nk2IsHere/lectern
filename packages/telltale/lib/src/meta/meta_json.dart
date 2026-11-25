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

/// The MetaValue tree [metaToJson] rendered as [j], as far as the JSON
/// keeps it: a class's stored version, a byte blob's bytes (back at its
/// length, zero-filled) and a record's tuple form (back as a list) are not
/// kept, and the event-key forms come back as plain maps. Enough for what
/// props and scenes hold (the cook reads an episode's agents from them).
Object? metaFromJson(Object? j) {
  int hex(Object? v) => BigInt.parse('$v', radix: 16).toSigned(64).toInt();
  switch (j) {
    case null || bool() || int() || double():
      return j;
    case 'NaN':
      return double.nan;
    case 'Infinity':
      return double.infinity;
    case '-Infinity':
      return double.negativeInfinity;
    case String():
      return j;
    case final List l:
      return [for (final e in l) metaFromJson(e)];
    case final Map m:
      if (m[r'$sym'] case final s?) return MetaSymbol(hex(s));
      if (m[r'$handle'] case final h?) {
        final t = m['typeCrc'];
        return t == null ? MetaHandle(hex(h)) : MetaHandleBase(hex(h), hex(t));
      }
      if (m[r'$f32bits'] case final b?) return MetaF32Bits(hex(b));
      if (m[r'$rawString'] case final String r) {
        return MetaRawString(Uint8List.fromList(latin1.encode(r)));
      }
      if (m[r'$u64'] case final u?) return MetaU64(hex(u));
      if (m[r'$bytes'] case final int n) return Uint8List(n);
      if (m[r'$map'] case final List entries) {
        return MetaMap([
          for (final e in entries.cast<List>())
            (metaFromJson(e[0]), metaFromJson(e[1])),
        ]);
      }
      if (m[r'$type'] == 'PropertySet') {
        // Entries of one type in a row are one group, as written.
        final groups = <MetaPropGroup>[];
        for (final p in (m['props'] as List? ?? const []).cast<Map>()) {
          final type = p['type'] as String;
          final key = (metaFromJson(p['key']) as MetaSymbol).crc;
          if (groups.isEmpty || groups.last.typeName != type) {
            groups.add(MetaPropGroup(type, []));
          }
          groups.last.entries.add((key, metaFromJson(p['value'])));
        }
        return MetaPropertySet(
          m['version'] as int,
          m['flags'] as int,
          [
            for (final h in (m['parents'] as List? ?? const []))
              switch (metaFromJson(h)) {
                final MetaHandle x => x.crc,
                final MetaHandleBase x => x.crc,
                _ => 0,
              },
          ],
          groups,
          embedded: m['embedded'] == null
              ? null
              : metaFromJson(m['embedded']) as MetaPropertySet,
        );
      }
      if (m[r'$type'] case final String type) {
        return MetaObject(
          type,
          fields: {
            for (final MapEntry(:key, :value) in m.entries)
              if (key != r'$type' && key != r'$extra')
                '$key': metaFromJson(value),
          },
          extra: {
            for (final MapEntry(:key, :value)
                in ((m[r'$extra'] as Map?) ?? const {}).entries)
              '$key': metaFromJson(value),
          },
        );
      }
      return {
        for (final MapEntry(:key, :value) in m.entries)
          '$key': metaFromJson(value),
      };
  }
  return j;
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
