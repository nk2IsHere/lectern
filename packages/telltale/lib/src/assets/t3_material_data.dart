import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import '../hash/crc64.dart';
import '../meta/meta_reader.dart';
import '../meta/meta_writer.dart';
import '../meta/registry.dart';
import '../meta/symbol_names.dart';
import '../meta/value.dart';

/// The typed JSON mirror's format tag (see formats/s2/materials.md "The
/// mirror").
const materialMirrorFormat = 'mcsm.material/1';

/// S2 `T3MaterialData` ⇄ its typed JSON mirror.
///
/// The mirror keeps every member under the exe's own member name, the
/// compiled slots as `{slot, data}` and raw buffers as base64, so
/// [materialFromJson] rebuilds the exact value and [encodeMaterial] the exact
/// bytes (formats/s2/materials.md "The mirror").
Map<String, Object?> materialToJson(MetaObject m, {SymbolNames? names}) {
  if (m.type != 'T3MaterialData') {
    throw TelltaleFormatError('not a T3MaterialData (${m.type})');
  }
  return {'format': materialMirrorFormat, 'material': _out(m, names)};
}

/// Inverse of [materialToJson].
MetaObject materialFromJson(Map<String, Object?> json) {
  if (json['format'] != materialMirrorFormat) {
    throw TelltaleFormatError('material mirror: format ${json['format']}');
  }
  return _in(json['material']) as MetaObject;
}

/// Reads one `T3MaterialData` from [bytes] at [offset] (its members start
/// there); returns the value and the end offset.
(MetaObject, int) decodeMaterial(
  Uint8List bytes,
  MetaTypeRegistry reg, {
  int offset = 0,
  String source = '?',
}) {
  final r = MetaReader(bytes, reg, source: source)..pos = offset;
  final m = r.readClass('T3MaterialData');
  return (m, r.pos);
}

/// The MetaStream bytes of [m] (members and compiled tail).
Uint8List encodeMaterial(MetaObject m, MetaTypeRegistry reg) =>
    (MetaWriter(reg)..writeClass(m)).takeBytes();

Object? _out(Object? x, SymbolNames? names) {
  switch (x) {
    case null || bool() || int() || String():
      return x;
    case final double d:
      if (d.isNaN) return {r'$f32bits': '7fc00000'};
      if (d.isInfinite) return {r'$float': d > 0 ? 'Infinity' : '-Infinity'};
      return d;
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
    case final MetaF32Bits f:
      return {r'$f32bits': f.bits.toRadixString(16).padLeft(8, '0')};
    case final MetaRawString r:
      return {r'$rawBase64': base64.encode(r.bytes)};
    case final MetaU64 u:
      return {r'$u64': hex64(u.value)};
    case final Uint8List b:
      return {r'$base64': base64.encode(b)};
    case final MetaMap m:
      return {
        r'$map': [
          for (final (k, v) in m.entries) [_out(k, names), _out(v, names)],
        ],
      };
    case final MetaObject o:
      return {
        r'$type': o.type,
        for (final e in o.fields.entries) e.key: _out(e.value, names),
        if (o.extra.isNotEmpty)
          r'$extra': {
            for (final e in o.extra.entries) e.key: _outExtra(e.value, names),
          },
      };
    case final List l:
      return [for (final e in l) _out(e, names)];
    default:
      throw TelltaleFormatError(
        'material mirror: no form for ${x.runtimeType}',
      );
  }
}

/// Compiled slots are `(slot, data)` records; everything else is a value.
Object? _outExtra(Object? x, SymbolNames? names) => x is List && x is! Uint8List
    ? [
        for (final e in x)
          e is (int, MetaObject)
              ? {'slot': e.$1, 'data': _out(e.$2, names)}
              : _out(e, names),
      ]
    : _out(x, names);

int _hex(Object? v) =>
    BigInt.parse(v as String, radix: 16).toSigned(64).toInt();

Object? _in(Object? x) {
  switch (x) {
    case null || bool() || int() || double() || String():
      return x;
    case final List l:
      return [
        for (final e in l)
          e is Map &&
                  !e.containsKey(r'$type') &&
                  e.containsKey('slot') &&
                  e.containsKey('data')
              ? (e['slot'] as int, _in(e['data']) as MetaObject)
              : _in(e),
      ];
    case final Map m:
      if (m.containsKey(r'$sym')) return MetaSymbol(_hex(m[r'$sym']));
      if (m.containsKey(r'$handle')) return MetaHandle(_hex(m[r'$handle']));
      if (m.containsKey(r'$u64')) return MetaU64(_hex(m[r'$u64']));
      if (m.containsKey(r'$f32bits')) {
        return MetaF32Bits(int.parse(m[r'$f32bits'] as String, radix: 16));
      }
      if (m.containsKey(r'$float')) {
        return m[r'$float'] == 'Infinity'
            ? double.infinity
            : double.negativeInfinity;
      }
      if (m.containsKey(r'$base64')) return base64.decode(m[r'$base64']);
      if (m.containsKey(r'$rawBase64')) {
        return MetaRawString(base64.decode(m[r'$rawBase64']));
      }
      if (m.containsKey(r'$map')) {
        return MetaMap([
          for (final p in (m[r'$map'] as List).cast<List>())
            (_in(p[0]), _in(p[1])),
        ]);
      }
      final type = m[r'$type'];
      if (type is! String) {
        throw TelltaleFormatError('material mirror: untyped object $m');
      }
      final extra = (m[r'$extra'] as Map?) ?? const {};
      return MetaObject(
        type,
        fields: {
          for (final e in m.entries)
            if (e.key != r'$type' && e.key != r'$extra')
              e.key as String: _in(e.value),
        },
        extra: {for (final e in extra.entries) e.key as String: _in(e.value)},
      );
    default:
      throw TelltaleFormatError('material mirror: bad value $x');
  }
}
