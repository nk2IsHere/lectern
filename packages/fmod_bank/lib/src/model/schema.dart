import 'dart:convert';
import 'dart:typed_data';

import '../strings.dart' show guidText;

/// One field of a bank chunk record (docs/formats/fmod-bank.md). It is present when
/// `since <= version < until` (bank FileVersion).
sealed class Field {
  const Field(this.name, {this.since, this.until});

  /// The record key. `''` inlines a struct's fields into the enclosing record, and
  /// marks the one field of a scalar list element.
  final String name;
  final int? since, until;
  bool presentAt(int v) =>
      (since == null || v >= since!) && (until == null || v < until!);
}

enum Prim { u8, b8, u16, u32, i32, f32, guid, string }

final class P extends Field {
  const P(super.name, this.type, {super.since, super.until});
  final Prim type;
}

/// A nested struct.
final class S extends Field {
  const S(super.name, this.fields, {super.since, super.until});
  final List<Field> fields;
}

/// u16 byte size, then [fields] filling exactly that many bytes.
final class Sized extends Field {
  const Sized(super.name, this.fields, {super.since, super.until});
  final List<Field> fields;
}

/// X16 `(n << 1) | 1`, then (n > 0) u16 element size and n elements of that size.
final class FixedList extends Field {
  const FixedList(super.name, this.element, {super.since, super.until});
  final List<Field> element;
}

/// X16 `n << 1`, then per element a u16 size and the element.
final class VersionedList extends Field {
  const VersionedList(super.name, this.element, {super.since, super.until});
  final List<Field> element;
}

/// i32 count, then that many elements.
final class CountedList extends Field {
  const CountedList(super.name, this.element, {super.since, super.until});
  final List<Field> element;
}

/// X16 length, then bytes (lowercase hex in the record).
final class Blob extends Field {
  const Blob(super.name, {super.since, super.until});
}

/// The fields for the value of the integer field [on], found in the enclosing records
/// (innermost first).
final class Switch extends Field {
  const Switch(this.on, this.cases, {super.since, super.until}) : super('');
  final String on;
  final Map<int, List<Field>> cases;
}

typedef _Scope = List<Map<String, Object?>>;

bool _scalar(List<Field> e) =>
    e.length == 1 && e.single.name.isEmpty && e.single is P;

Object? _lookup(String key, _Scope scope, Never Function(String) bad) {
  for (final m in scope.reversed) {
    if (m.containsKey(key)) return m[key];
  }
  bad('switch field $key is not set');
}

/// Windows-layout bytes of GUID text `8-4-4-4-12`.
Uint8List guidBytesOf(String text) {
  final h = text.replaceAll('-', '');
  if (h.length != 32 || int.tryParse(h.substring(0, 8), radix: 16) == null) {
    throw FormatException('bad GUID text "$text"');
  }
  final raw = [
    for (var i = 0; i < 32; i += 2) int.parse(h.substring(i, i + 2), radix: 16),
  ];
  return Uint8List.fromList([
    raw[3],
    raw[2],
    raw[1],
    raw[0],
    raw[5],
    raw[4],
    raw[7],
    raw[6],
    ...raw.sublist(8),
  ]);
}

String _hex(List<int> b) =>
    [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

class RecordReader {
  RecordReader(this.bytes, this.version, this.what)
    : _d = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final int version;
  final String what;
  final ByteData _d;
  var _p = 0;

  Never _bad(String m) => throw FormatException('$what: $m');

  int _take(int n) {
    if (_p + n > bytes.length) {
      _bad('read of $n at $_p overruns ${bytes.length} bytes');
    }
    return (_p += n) - n;
  }

  int _u16() => _d.getUint16(_take(2), Endian.little);
  int _x16() {
    final v = _u16();
    return v & 0x8000 == 0 ? v : (v & 0x7FFF) | _u16() << 15;
  }

  Map<String, Object?> read(List<Field> fields) {
    final m = <String, Object?>{};
    _fields(fields, m, [m]);
    if (_p != bytes.length) _bad('${bytes.length - _p} bytes left over');
    return m;
  }

  Object? _prim(Prim t) => switch (t) {
    Prim.u8 => bytes[_take(1)],
    Prim.b8 => switch (bytes[_take(1)]) {
      0 => false,
      1 => true,
      final v => _bad('bool byte $v at ${_p - 1}'),
    },
    Prim.u16 => _u16(),
    Prim.u32 => _d.getUint32(_take(4), Endian.little),
    Prim.i32 => _d.getInt32(_take(4), Endian.little),
    Prim.f32 => _f32(),
    Prim.guid => guidText(bytes.sublist(_take(16), _p)),
    Prim.string => _string(),
  };

  Object _f32() {
    final p = _take(4);
    final v = _d.getFloat32(p, Endian.little);
    return v.isFinite
        ? v
        : 'f32:${_d.getUint32(p, Endian.little).toRadixString(16).padLeft(8, '0')}';
  }

  String _string() {
    final n = _x16();
    final p = _take(n);
    try {
      return utf8.decode(bytes.sublist(p, p + n));
    } on FormatException {
      _bad('string at $p is not UTF-8');
    }
  }

  Object? _element(List<Field> e, _Scope scope) {
    if (_scalar(e)) return _prim((e.single as P).type);
    final m = <String, Object?>{};
    _fields(e, m, [...scope, m]);
    return m;
  }

  void _nest(
    String name,
    List<Field> fields,
    Map<String, Object?> into,
    _Scope scope,
  ) {
    if (name.isEmpty) return _fields(fields, into, scope);
    final m = <String, Object?>{};
    _fields(fields, m, [...scope, m]);
    into[name] = m;
  }

  void _fields(List<Field> fields, Map<String, Object?> into, _Scope scope) {
    for (final f in fields) {
      if (!f.presentAt(version)) continue;
      switch (f) {
        case P():
          into[f.name] = _prim(f.type);
        case S():
          _nest(f.name, f.fields, into, scope);
        case Sized():
          final size = _u16(), start = _p;
          if (start + size > bytes.length) {
            _bad('sized ${f.name} of $size at $start overruns');
          }
          _nest(f.name, f.fields, into, scope);
          if (_p - start != size) {
            _bad('sized ${f.name}: read ${_p - start} of $size bytes');
          }
        case FixedList():
          final h = _x16();
          if (h & 1 != 1) {
            _bad('${f.name}: fixed list header $h has no element-size flag');
          }
          final out = <Object?>[];
          if (h >> 1 > 0) {
            final size = _u16();
            for (var i = 0; i < h >> 1; i++) {
              final s = _p;
              out.add(_element(f.element, scope));
              if (_p - s != size) {
                _bad('${f.name}: element $i read ${_p - s} of $size bytes');
              }
            }
          }
          into[f.name] = out;
        case VersionedList():
          final h = _x16();
          if (h & 1 != 0) {
            _bad('${f.name}: versioned list header $h has the fixed-list flag');
          }
          final out = <Object?>[];
          for (var i = 0; i < h >> 1; i++) {
            final size = _u16(), s = _p;
            out.add(_element(f.element, scope));
            if (_p - s != size) {
              _bad('${f.name}: element $i read ${_p - s} of $size bytes');
            }
          }
          into[f.name] = out;
        case CountedList():
          final n = _d.getInt32(_take(4), Endian.little);
          if (n < 0 || n > bytes.length - _p) _bad('${f.name}: count $n');
          into[f.name] = [
            for (var i = 0; i < n; i++) _element(f.element, scope),
          ];
        case Blob():
          final n = _x16();
          final p = _take(n);
          into[f.name] = _hex(bytes.sublist(p, p + n));
        case Switch():
          final v = _lookup(f.on, scope, _bad);
          final c = f.cases[v] ?? _bad('${f.on} = $v has no known layout');
          _fields(c, into, scope);
      }
    }
  }
}

class RecordWriter {
  RecordWriter(this.version, this.what);
  final int version;
  final String what;

  Never _bad(String m) => throw FormatException('$what: $m');

  Uint8List write(List<Field> fields, Map<String, Object?> record) {
    final b = BytesBuilder();
    _fields(fields, record, [record], b);
    return b.takeBytes();
  }

  static Uint8List _u16(int v) =>
      Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
  static Uint8List _u32(int v) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
  static List<int> _x16(int v) =>
      v < 0x8000 ? _u16(v) : [..._u16((v & 0x7FFF) | 0x8000), ..._u16(v >> 15)];

  Object? _get(Map<String, Object?> m, String key) =>
      m.containsKey(key) ? m[key] : _bad('record has no "$key"');

  void _prim(Prim t, Object? v, BytesBuilder b) {
    final d = ByteData(4);
    switch (t) {
      case Prim.u8:
        b.addByte(v as int);
      case Prim.b8:
        b.addByte((v as bool) ? 1 : 0);
      case Prim.u16:
        b.add(_u16(v as int));
      case Prim.u32:
        b.add(_u32(v as int));
      case Prim.i32:
        d.setInt32(0, v as int, Endian.little);
        b.add(d.buffer.asUint8List());
      case Prim.f32:
        if (v is String && v.startsWith('f32:')) {
          d.setUint32(0, int.parse(v.substring(4), radix: 16), Endian.little);
        } else {
          d.setFloat32(0, (v as num).toDouble(), Endian.little);
        }
        b.add(d.buffer.asUint8List());
      case Prim.guid:
        b.add(guidBytesOf(v as String));
      case Prim.string:
        final s = utf8.encode(v as String);
        b
          ..add(_x16(s.length))
          ..add(s);
    }
  }

  Uint8List _element(
    List<Field> e,
    Object? v,
    List<Map<String, Object?>> scope,
  ) {
    final b = BytesBuilder();
    if (_scalar(e)) {
      _prim((e.single as P).type, v, b);
    } else {
      final m = v as Map<String, Object?>;
      _fields(e, m, [...scope, m], b);
    }
    return b.takeBytes();
  }

  void _fields(
    List<Field> fields,
    Map<String, Object?> m,
    List<Map<String, Object?>> scope,
    BytesBuilder b,
  ) {
    for (final f in fields) {
      if (!f.presentAt(version)) continue;
      switch (f) {
        case P():
          _prim(f.type, _get(m, f.name), b);
        case S():
          final inner = f.name.isEmpty
              ? m
              : _get(m, f.name) as Map<String, Object?>;
          _fields(
            f.fields,
            inner,
            f.name.isEmpty ? scope : [...scope, inner],
            b,
          );
        case Sized():
          final inner = f.name.isEmpty
              ? m
              : _get(m, f.name) as Map<String, Object?>;
          final sb = BytesBuilder();
          _fields(
            f.fields,
            inner,
            f.name.isEmpty ? scope : [...scope, inner],
            sb,
          );
          b
            ..add(_u16(sb.length))
            ..add(sb.takeBytes());
        case FixedList():
          final items = [
            for (final v in _get(m, f.name) as List)
              _element(f.element, v, scope),
          ];
          b.add(_x16(items.length << 1 | 1));
          if (items.isNotEmpty) {
            if (items.any((e) => e.length != items.first.length)) {
              _bad('${f.name}: fixed-list elements differ in size');
            }
            b.add(_u16(items.first.length));
            for (final e in items) {
              b.add(e);
            }
          }
        case VersionedList():
          final items = _get(m, f.name) as List;
          b.add(_x16(items.length << 1));
          for (final v in items) {
            final e = _element(f.element, v, scope);
            b
              ..add(_u16(e.length))
              ..add(e);
          }
        case CountedList():
          final items = _get(m, f.name) as List;
          final d = ByteData(4)..setInt32(0, items.length, Endian.little);
          b.add(d.buffer.asUint8List());
          for (final v in items) {
            b.add(_element(f.element, v, scope));
          }
        case Blob():
          final h = _get(m, f.name) as String;
          final raw = [
            for (var i = 0; i < h.length; i += 2)
              int.parse(h.substring(i, i + 2), radix: 16),
          ];
          b
            ..add(_x16(raw.length))
            ..add(raw);
        case Switch():
          final v = _lookup(f.on, scope, _bad);
          _fields(
            f.cases[v] ?? _bad('${f.on} = $v has no known layout'),
            m,
            scope,
            b,
          );
      }
    }
  }
}
