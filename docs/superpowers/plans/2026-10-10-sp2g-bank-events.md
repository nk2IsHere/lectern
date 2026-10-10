# SP2g — Bank Event Model (audio stage 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `fmod_bank` decodes every metadata chunk of an FMOD Studio 1.x bank (FileVersion 0x3F for S1, 0x58 for S2) into records, proves the decode is complete by rebuilding each bank byte-for-byte, and resolves each event into a JSON view:
- timeline placements, markers, tempo and transitions;
- parameter sheets;
- instruments, down to the FSB5 sample each waveform plays;
- automation curves and modulators;
- buses.

`mcsm slice` writes both per bank: `model.json` (the lossless chunk tree) and `events.json` (the resolved view).

**Architecture:**
- **`packages/fmod_bank/lib/src/model/schema.dart`:** a small field-layout language plus a generic `RecordReader`/`RecordWriter`.
  - Field kinds: primitives, struct, sized struct, fixed/versioned/counted lists, blob, switch.
  - Every field may carry `since`/`until` version gates.
- **`model/chunks.dart`:** one layout per chunk id, transcribed from `docs/formats/fmod-bank.md` (proven on our bytes by `research/2026-10-10/audio/fev_events.py`).
- **`model/bank_model.dart`:** `BankModel.parse` walks the RIFF tree strictly.
  - Checks: pad bytes, collection `LCNT`, item child sequences, SNDH ↔ SND.
  - Decodes every record chunk, and keeps raw only what is not metadata (`SND ` bodies, the strings bank `STDT`, empty chunks).
  - Rebuilds the bank with `toBytes()` and exports `toJson()`.
- **`model/events.dart`:** `resolveEvents` indexes records by GUID and ports the research `Resolver` (event → timeline/parameters → instruments → WAV → sample) to Dart. It reports every broken reference or invariant as a problem string.
- **`tools/mcsm`:** `convertBank` adds `model.json` and `events.json`. A bank whose model fails to parse, or whose events have problems, is `partial` and counts as failed.

**Tech Stack:** Dart 3.13, no new dependencies. The only dev dependency is `telltale`, already present, for gamedata tests.

**Spec:** `docs/superpowers/specs/2026-10-10-slice-converters-design.md`, "Audio (D5 = A)", stage 2, plus D5 in `docs/memory/decision-sp2-converters.md` ("event JSON + Ogg samples, and our own event player later").
- Formats: `docs/formats/fmod-bank.md`.
- Research: `research/2026-10-10/REPORT-fmod-events.md`, `research/2026-10-10/audio/fev_events.py` (decoders L235-568, tree L589-788, resolver L857-1247) and `research/2026-10-10/audio/fev/summary_s1.txt` (expected counts).

## Global Constraints

- **Pure Dart:** no Flutter and no FFI. `fmod_bank` has no runtime dependency on `telltale`, which stays a dev dependency only.
- **Supported versions:** bank FileVersion 0x3F and 0x58 only. Any other version is a `FormatException` naming it, because gates are proven only at these two points.
- **Malformed input is a `FormatException`.** It is never a `RangeError`, `StateError` or `TypeError`, and nothing is skipped silently:
  - an unknown chunk id, collection or item shape;
  - a non-zero pad byte;
  - an LCNT mismatch;
  - left-over bytes.
- **Lossless:**
  - Every metadata byte is a record field, a verified structural count or size, or a verified zero pad.
  - `BankModel.parse(b).toBytes()` must equal `b` for every S1 and S2 bank.
  - Non-finite f32 values are kept as `'f32:xxxxxxxx'` bit strings so they survive JSON and the writer.
  - `CURV` point X is kept as raw `xBits` (u32): it is f32 or u32 depending on the controller's input.
- **Record JSON:**
  - keys are camelCase;
  - GUIDs are lowercase `8-4-4-4-12` text without braces, the same form as `guidText`;
  - blobs are lowercase hex.
- **Output:** written only under the slice output (`/Volumes/external/mcsm-data/…`). Nothing game-derived is committed; tests may assert counts.

## Review Focus

1. **f32 edge cases:** NaN (with payload), ±Infinity and −0.0 must round-trip through `RecordReader` → JSON → `RecordWriter` to the same bytes.
2. **Malformed sizes:**
   - X16 long form;
   - a fixed-list header without its flag bit;
   - an element size that doesn't match;
   - a sized struct that overruns;
   - a negative or huge i32 count.

   Each must be a `FormatException` naming the chunk.
3. **Unknown input fails loudly:** an unknown chunk id, collection type or item child order, or an unsupported version, is a `FormatException`, never a skip.
4. **Event instrument cycles:** an event instrument that reaches its own event, or nesting deeper than 8, becomes a problem string, not unbounded recursion.
5. **Partial banks:** a bank whose model fails, or has problems, still writes its samples, but is `partial` and counted as failed.

---

### Task 1: Record schema codec

**Files:**
- Create: `packages/fmod_bank/lib/src/model/schema.dart`
- Modify: `packages/fmod_bank/lib/fmod_bank.dart` (exports)
- Test: `packages/fmod_bank/test/model/schema_test.dart`

**Interfaces:**
- Produces:
  - `sealed class Field {String name; int? since, until; bool presentAt(int v)}` with subclasses `P(name, Prim)`, `S(name, fields)`, `Sized(name, fields)`, `FixedList(name, element)`, `VersionedList(name, element)`, `CountedList(name, element)`, `Blob(name)` and `Switch(on, cases)`;
  - `enum Prim {u8, b8, u16, u32, i32, f32, guid, string}`;
  - `RecordReader(Uint8List bytes, int version, String what).read(List<Field>) → Map<String, Object?>`;
  - `RecordWriter(int version, String what).write(List<Field>, Map<String, Object?>) → Uint8List`;
  - `Uint8List guidBytesOf(String text)`.
  - Rules: a field named `''` inlines a struct's fields into the enclosing record. A list element made of one field named `''` is a scalar.

- [ ] **Step 1: Write the failing tests**

```dart
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

void main() {
  const box = [P('instrument', Prim.guid), P('start', Prim.u32), P('length', Prim.u32)];
  final layout = <Field>[
    const P('guid', Prim.guid),
    const P('flag', Prim.b8),
    const P('gated', Prim.i32, since: 0x40),
    const P('old', Prim.u16, until: 0x40),
    const Sized('routable', [P('output', Prim.guid), P('mask', Prim.u32)]),
    const FixedList('boxes', box),
    const FixedList('ids', [P('', Prim.guid)]),
    const VersionedList('names', [P('name', Prim.string), P('value', Prim.f32)]),
    const P('type', Prim.i32),
    const Switch('type', {
      1: [P('amount', Prim.f32)],
      2: [Blob('data')],
    }),
  ];
  final g = '01234567-89ab-cdef-0123-456789abcdef';
  final record = <String, Object?>{
    'guid': g,
    'flag': true,
    'old': 7,
    'routable': {'output': g, 'mask': 3},
    'boxes': [
      {'instrument': g, 'start': 10, 'length': 20},
    ],
    'ids': [g, g],
    'names': [
      {'name': 'IgnorePlayerOrigin', 'value': 1.0},
    ],
    'type': 2,
    'data': '00ff10',
  };

  test('writer then reader round-trips a record at a version', () {
    final b = RecordWriter(0x3F, 't').write(layout, record);
    expect(RecordReader(b, 0x3F, 't').read(layout), record);
    expect(RecordWriter(0x3F, 't').write(layout, RecordReader(b, 0x3F, 't').read(layout)), b);
  });

  test('gates pick fields by version', () {
    final at58 = {...record}..remove('old');
    at58['gated'] = -5;
    final b = RecordWriter(0x58, 't').write(layout, at58);
    expect(RecordReader(b, 0x58, 't').read(layout), at58);
  });

  test('guid bytes are Windows layout', () {
    expect(guidBytesOf('01234567-89ab-cdef-0123-456789abcdef'), [
      0x67, 0x45, 0x23, 0x01, 0xab, 0x89, 0xef, 0xcd, //
      0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef,
    ]);
  });

  test('non-finite and negative-zero f32 keep their bits', () {
    const f = [P('v', Prim.f32)];
    for (final bits in [0x7fc00001, 0xff800000, 0x7f800000, 0x80000000, 0x3f800000]) {
      final b = Uint8List(4)..buffer.asByteData().setUint32(0, bits, Endian.little);
      final r = RecordReader(b, 0x3F, 't').read(f);
      expect(RecordWriter(0x3F, 't').write(f, r), b, reason: bits.toRadixString(16));
    }
    final nan = Uint8List(4)..buffer.asByteData().setUint32(0, 0x7fc00001, Endian.little);
    expect(RecordReader(nan, 0x3F, 't').read(f), {'v': 'f32:7fc00001'});
  });

  test('X16 long form counts', () {
    const f = [Blob('data')];
    final r = {'data': 'ab' * 0x8001};
    final b = RecordWriter(0x3F, 't').write(f, r);
    expect(b.sublist(0, 4), [0x01, 0x80, 0x01, 0x00]);
    expect(RecordReader(b, 0x3F, 't').read(f), r);
  });

  group('malformed input is a FormatException naming the chunk', () {
    void bad(List<Field> f, List<int> b, String needle) => expect(
      () => RecordReader(bytes(b), 0x3F, 'EVTB@12').read(f),
      throwsA(isA<FormatException>()
          .having((e) => e.message, 'm', allOf(contains('EVTB@12'), contains(needle)))),
    );
    test('overrun', () => bad(const [P('a', Prim.u32)], [1, 2], 'overruns'));
    test('left-over bytes', () => bad(const [P('a', Prim.u8)], [1, 2], 'left over'));
    test('bool other than 0/1', () => bad(const [P('a', Prim.b8)], [2], 'bool'));
    test('fixed list without flag bit', () =>
        bad(const [FixedList('l', [P('', Prim.u32)])], [2, 0, 4, 0, 1, 0, 0, 0], 'fixed list'));
    test('element size mismatch', () =>
        bad(const [FixedList('l', [P('', Prim.u32)])], [3, 0, 5, 0, 1, 0, 0, 0, 0], 'element'));
    test('versioned list with flag bit', () =>
        bad(const [VersionedList('l', [P('', Prim.u8)])], [3, 0], 'versioned list'));
    test('sized struct mismatch', () =>
        bad(const [Sized('s', [P('a', Prim.u8)])], [2, 0, 1, 1], 'sized'));
    test('negative counted list', () =>
        bad(const [CountedList('l', [P('', Prim.u8)])], [0xff, 0xff, 0xff, 0xff], 'count'));
    test('switch without a case', () =>
        bad(const [P('t', Prim.i32), Switch('t', {1: []})], [9, 0, 0, 0], 't = 9'));
    test('bad utf-8', () => bad(const [P('s', Prim.string)], [1, 0, 0xff], 'string'));
  });
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `cd packages/fmod_bank && dart test test/model/schema_test.dart`
Expected: FAIL. The compile errors name the missing `Field`/`RecordReader`.

- [ ] **Step 3: Implement `schema.dart`**

```dart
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

bool _scalar(List<Field> e) => e.length == 1 && e.single.name.isEmpty && e.single is P;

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
  final raw = [for (var i = 0; i < 32; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
  return Uint8List.fromList([
    raw[3], raw[2], raw[1], raw[0], raw[5], raw[4], raw[7], raw[6], ...raw.sublist(8),
  ]);
}

String _hex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

class RecordReader {
  RecordReader(this.bytes, this.version, this.what) : _d = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final int version;
  final String what;
  final ByteData _d;
  var _p = 0;

  Never _bad(String m) => throw FormatException('$what: $m');

  int _take(int n) {
    if (_p + n > bytes.length) _bad('read of $n at $_p overruns ${bytes.length} bytes');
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
    return v.isFinite ? v : 'f32:${_d.getUint32(p, Endian.little).toRadixString(16).padLeft(8, '0')}';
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

  void _nest(String name, List<Field> fields, Map<String, Object?> into, _Scope scope) {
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
          if (start + size > bytes.length) _bad('sized ${f.name} of $size at $start overruns');
          _nest(f.name, f.fields, into, scope);
          if (_p - start != size) _bad('sized ${f.name}: read ${_p - start} of $size bytes');
        case FixedList():
          final h = _x16();
          if (h & 1 != 1) _bad('${f.name}: fixed list header $h has no element-size flag');
          final out = <Object?>[];
          if (h >> 1 > 0) {
            final size = _u16();
            for (var i = 0; i < h >> 1; i++) {
              final s = _p;
              out.add(_element(f.element, scope));
              if (_p - s != size) _bad('${f.name}: element $i read ${_p - s} of $size bytes');
            }
          }
          into[f.name] = out;
        case VersionedList():
          final h = _x16();
          if (h & 1 != 0) _bad('${f.name}: versioned list header $h has the fixed-list flag');
          final out = <Object?>[];
          for (var i = 0; i < h >> 1; i++) {
            final size = _u16(), s = _p;
            out.add(_element(f.element, scope));
            if (_p - s != size) _bad('${f.name}: element $i read ${_p - s} of $size bytes');
          }
          into[f.name] = out;
        case CountedList():
          final n = _d.getInt32(_take(4), Endian.little);
          if (n < 0 || n > bytes.length - _p) _bad('${f.name}: count $n');
          into[f.name] = [for (var i = 0; i < n; i++) _element(f.element, scope)];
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

  static Uint8List _u16(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
  static Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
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

  Uint8List _element(List<Field> e, Object? v, List<Map<String, Object?>> scope) {
    final b = BytesBuilder();
    if (_scalar(e)) {
      _prim((e.single as P).type, v, b);
    } else {
      final m = v as Map<String, Object?>;
      _fields(e, m, [...scope, m], b);
    }
    return b.takeBytes();
  }

  void _fields(List<Field> fields, Map<String, Object?> m, List<Map<String, Object?>> scope, BytesBuilder b) {
    for (final f in fields) {
      if (!f.presentAt(version)) continue;
      switch (f) {
        case P():
          _prim(f.type, _get(m, f.name), b);
        case S():
          final inner = f.name.isEmpty ? m : _get(m, f.name) as Map<String, Object?>;
          _fields(f.fields, inner, f.name.isEmpty ? scope : [...scope, inner], b);
        case Sized():
          final inner = f.name.isEmpty ? m : _get(m, f.name) as Map<String, Object?>;
          final sb = BytesBuilder();
          _fields(f.fields, inner, f.name.isEmpty ? scope : [...scope, inner], sb);
          b
            ..add(_u16(sb.length))
            ..add(sb.takeBytes());
        case FixedList():
          final items = [for (final v in _get(m, f.name) as List) _element(f.element, v, scope)];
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
          final raw = [for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
          b
            ..add(_x16(raw.length))
            ..add(raw);
        case Switch():
          final v = _lookup(f.on, scope, _bad);
          _fields(f.cases[v] ?? _bad('${f.on} = $v has no known layout'), m, scope, b);
      }
    }
  }
}
```

Export it from `lib/fmod_bank.dart`: `export 'src/model/schema.dart';`.

- [ ] **Step 4: Run the tests to see them pass**

Run: `cd packages/fmod_bank && dart format . && dart analyze && dart test test/model/schema_test.dart`
Expected: PASS, no analyzer issues.

- [ ] **Step 5: Commit**

```bash
git add packages/fmod_bank && git commit -m "fmod_bank: record schema codec (gated fields, lists, switch, exact reader/writer)"
```

### Task 2: Chunk layouts at 0x3F and 0x58

**Files:**
- Create: `packages/fmod_bank/lib/src/model/chunks.dart`
- Test: `packages/fmod_bank/test/model/chunks_test.dart`

**Interfaces:**
- Consumes: Task 1's `Field` family.
- Produces:
  - `const supportedBankVersions = {0x3F, 0x58}`;
  - `List<Field>? chunkLayout(String id, int version)`, which gives the layout of a record chunk or null. `'MODU'` as a bare chunk is the pre-0x55 modulator; `'MODB'` is the 0x55+ header form.

- [ ] **Step 1: Write the failing tests** (hand-built bytes for the layouts most likely to be wrong)

```dart
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart';
import 'package:test/test.dart';

void main() {
  const g = '01234567-89ab-cdef-0123-456789abcdef';
  Uint8List u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
  Uint8List f32(double v) => Uint8List(4)..buffer.asByteData().setFloat32(0, v, Endian.little);
  final gb = guidBytesOf(g);
  Map<String, Object?> read(String id, int v, List<int> b) =>
      RecordReader(Uint8List.fromList(b), v, id).read(chunkLayout(id, v)!);

  test('SNAB entry is {u32 id, GUID target, u32 property, f32 value} (not FBP order)', () {
    final r = read('SNAB', 0x3F, [
      ...gb, ...u32(5), // guid, priority
      3, 0, 28, 0, ...u32(9), ...gb, ...u32(1000), ...f32(0.5), // one 28-byte entry
      1, ...u32(2), ...f32(1),
    ]);
    expect(r['entries'], [
      {'id': 9, 'target': g, 'propertyIndex': 1000, 'value': 0.5},
    ]);
  });

  test('CURV keeps X as raw bits', () {
    final r = read('CURV', 0x3F, [...gb, ...gb, 3, 0, 16, 0, ...u32(48000), ...f32(1), ...f32(0), ...u32(1)]);
    expect((r['points'] as List).single, {'xBits': 48000, 'y': 1.0, 'shape': 0.0, 'type': 1});
  });

  test('WAV body is sized; S2 adds loading mode', () {
    expect(read('WAV ', 0x3F, [...gb, 8, 0, ...u32(0), ...u32(699)]),
        {'guid': g, 'soundBankIndex': 0, 'subsoundIndex': 699});
    expect(read('WAV ', 0x58, [...gb, 12, 0, ...u32(0), ...u32(7), ...u32(2)]),
        {'guid': g, 'soundBankIndex': 0, 'subsoundIndex': 7, 'loadingMode': 2});
  });

  test('MODU pre-0x55: sized body by type; MODB at 0x58: sized header then body', () {
    final r = read('MODU', 0x3F, [...gb, ...gb, ...u32(1), ...u32(1), 8, 0, ...f32(-2), ...f32(2)]);
    expect(r['body'], {'minimum': -2.0, 'maximum': 2.0});
    final m = read('MODB', 0x58, [44, 0, ...gb, ...gb, ...u32(1), ...u32(1), ...u32(0), ...f32(0.25)]);
    expect(m['type'], 1);
    expect(m['body'], {'amount': 0.25});
  });

  test('PMEF parameters by type', () {
    final r = read('PMEF', 0x3F, [
      ...u32(3), ...u32(0), ...f32(1.5), ...u32(2), 1, ...u32(3), 2, 0, 0xab, 0xcd,
    ]);
    expect(r['parameters'], [
      {'type': 0, 'value': 1.5},
      {'type': 2, 'value': true},
      {'type': 3, 'data': 'abcd'},
    ]);
  });

  test('every layout round-trips a zero-filled record of its minimum shape', () {
    // A reader over the writer's output for an all-defaults record is the identity.
    for (final v in supportedBankVersions) {
      for (final id in chunkIds) {
        final layout = chunkLayout(id, v);
        if (layout == null) continue;
        final w = RecordWriter(v, id);
        final rec = defaultRecord(layout, v);
        final b = w.write(layout, rec);
        expect(RecordReader(b, v, id).read(layout), rec, reason: '$id@$v');
      }
    }
  });

  test('unsupported versions have no layouts', () {
    expect(chunkLayout('EVTB', 0x40), isNull);
  });
}
```

`chunkIds` and `defaultRecord(layout, version)` (zeros, `false`, the zero GUID, `''`, empty lists, the first switch case) are exported from `chunks.dart` for tests and tools.

- [ ] **Step 2: Run them to see them fail**

Run: `cd packages/fmod_bank && dart test test/model/chunks_test.dart`
Expected: FAIL (no `chunkLayout`).

- [ ] **Step 3: Implement `chunks.dart`** (layouts transcribed from `docs/formats/fmod-bank.md`; gates as in `fev_events.py`)

```dart
import 'schema.dart';

/// Bank FileVersions whose layouts are proven on our bytes (S1 0x3F, S2 0x58).
const supportedBankVersions = {0x3F, 0x58};

const _zeroGuid = '00000000-0000-0000-0000-000000000000';

P _u8(String n) => P(n, Prim.u8);
P _b8(String n, {int? since, int? until}) => P(n, Prim.b8, since: since, until: until);
P _u16(String n) => P(n, Prim.u16);
P _u32(String n, {int? since, int? until}) => P(n, Prim.u32, since: since, until: until);
P _i32(String n, {int? since, int? until}) => P(n, Prim.i32, since: since, until: until);
P _f32(String n, {int? since, int? until}) => P(n, Prim.f32, since: since, until: until);
P _guid(String n) => P(n, Prim.guid);
P _str(String n) => P(n, Prim.string);
FixedList _guids(String n, {int? since, int? until}) =>
    FixedList(n, const [P('', Prim.guid)], since: since, until: until);
final _routable = Sized('routable', [_guid('output'), _u32('channelLayout'), _u32('channelMask')]);
final _mixerStrip = Sized('mixerStrip', [_f32('volume'), _f32('pitch')]);
final _quantization = S('quantization', [_u32('unit'), _i32('multiplier')]);
final _box = [_guid('instrument'), _u32('start'), _u32('length')];
final _condition = [_guid('parameter'), _f32('minimum'), _f32('maximum')];
final _ahdsr = [
  for (final n in ['initial', 'peak', 'sustain', 'attack', 'hold', 'decay', 'release',
      'attackShape', 'decayShape', 'releaseShape'])
    _f32(n),
];
final _lfo = [_u32('shape'), _u32('flags'), _f32('rate'), _f32('amount'), _f32('phase'), _f32('direction')];

final Map<String, List<Field>> _layouts = {
  'FMT ': [_u32('fileVersion'), _u32('compatVersion')],
  'BNKI': [
    _guid('guid'), _u32('hashLow'), _u32('hashHigh'),
    _i32('topLevelEventCount', since: 0x41), _i32('exportFlags', since: 0x4D),
  ],
  'LCNT': [_u32('count')],
  'SNDH': [FixedList('sounds', [_u32('offset'), _u32('size')])],
  'IBSB': [_guid('guid'), _routable],
  'GBSB': [_guid('guid'), _routable],
  'RBSB': [_guid('guid'), _routable],
  'MBSB': [_guid('guid'), Sized('routable', _routable.fields, since: 0x49)],
  'BUS ': [
    _u8('flags'), _u32('inputChannelLayout'), _guids('preFaderEffects'), _guids('postFaderEffects'),
    _mixerStrip, _i32('maxPolyphony', since: 0x42), _i32('polyphonyLimitBehavior', since: 0x42),
  ],
  'BEFB': [_guid('guid'), _u32('inputChannelLayout'), _u32('dspType'), _b8('bypass')],
  'PEFB': [_guid('guid'), _u32('inputChannelLayout'), _str('plugin'), _str('name'), _b8('bypass')],
  'PMEF': [
    CountedList('parameters', [
      _i32('type'),
      Switch('type', {
        0: [_f32('value')],
        1: [_f32('value')],
        2: [_b8('value')],
        3: [const Blob('data')],
      }),
    ]),
  ],
  'SEFB': [_guid('guid'), _u32('inputChannelLayout'), _guid('returnBus'), _f32('level'), _b8('bypass')],
  'EVTB': [
    _guid('guid'), _guid('snapshot'), _guid('timeline'), _guid('inputBus'), _guid('masterTrack'),
    _i32('maxPolyphony'), _i32('priority'), _u8('legacyU8'), _i32('schedulingMode'),
    _guids('parameterLayouts'),
    VersionedList('userFloats', [_str('name'), _f32('value')]),
    VersionedList('userStrings', [_str('key'), _str('value')]),
    _f32('dopplerScale'), _i32('polyphonyLimitBehavior'), _f32('triggerCooldown', since: 0x4E),
  ],
  'TLNB': [
    _guid('guid'), _guid('legacyParent'),
    FixedList('triggerBoxes', _box), FixedList('timelockedTriggerBoxes', _box),
    FixedList('legacyU32s', const [P('', Prim.u32)]),
    VersionedList('namedMarkers', [_guid('guid'), _u32('position'), _str('name')]),
    FixedList('tempoMarkers', [
      _guid('guid'), _u32('timeSignatureA'), _u32('timeSignatureB'), _u32('position'), _f32('tempo'),
    ]),
  ],
  'CTRO': [_guids('controllers')],
  'TRNB': [
    _guid('guid'), _guid('destination'), _u32('start'), _u32('end'),
    S('condition', _condition, until: 0x43), FixedList('conditions', _condition, since: 0x43),
    _quantization, _f32('chancePercent'), _u32('flags'), _b8('legacyBool'),
  ],
  'TRTL': [
    _u32('length'),
    FixedList('fadeOverrides', [_guid('controller'), _guid('curve')]),
    FixedList('timelockedTriggerBoxes', _box), FixedList('triggeredTriggerBoxes', _box),
    _u32('leadIn'), _u32('leadOut'),
    FixedList('leadInCurves', [_guid('bus'), _guid('curve')]),
    FixedList('leadOutCurves', [_guid('bus'), _guid('curve')]),
    _guid('curveMapping'),
  ],
  'PMLB': [
    _guid('guid'), _guid('parameter'), _guid('legacyParent'),
    FixedList('triggerBoxes', [_guid('instrument'), _f32('start'), _f32('length')]),
  ],
  'PRMB': [
    _guid('guid'), _b8('legacyBoolA'), _u32('type'), _str('name'), _f32('minimum'), _f32('maximum'),
    _f32('defaultValue'), _f32('velocity'), _f32('seekSpeed'), _b8('legacyBoolB'), _guids('legacyGuids'),
    _f32('seekSpeedDown', since: 0x53), _b8('legacyBoolC', since: 0x53),
  ],
  'CTRL': [_guid('guid'), _guid('propertyOwner'), _guid('input'), _guid('curve'), _i32('propertyIndex')],
  'CURV': [
    _guid('guid'), _guid('owner'),
    FixedList('points', [_u32('xBits'), _f32('y'), _f32('shape'), _u32('type')]),
  ],
  'MAP ': [_guid('guid'), FixedList('points', [_f32('x'), _f32('y')])],
  'PROP': [
    _u32('index'), _u16('method'), _u16('type'), _guid('mapping'), _guids('controllers'), _guids('modulators'),
  ],
  'MODU': [
    _guid('guid'), _guid('owner'), _i32('propertyIndex'), _i32('type'),
    Sized('body', [
      Switch('type', {
        0: _ahdsr,
        1: [_f32('minimum'), _f32('maximum')],
        2: [_f32('minimum'), _f32('maximum'), _f32('thresholdMin'), _f32('thresholdMax'), _guid('effect')],
        3: _lfo,
      }),
    ]),
  ],
  'MODB': [
    Sized('', [_guid('guid'), _guid('owner'), _i32('propertyIndex'), _i32('type'), _i32('propertyType')]),
    S('body', [
      Switch('type', {
        0: _ahdsr,
        1: [_f32('amount')],
        2: [_f32('amount'), _f32('thresholdMin'), _f32('thresholdMax'), _f32('attack'), _f32('release')],
        3: _lfo,
      }),
    ]),
  ],
  'INST': [
    _guid('timeline'), _f32('volume'), _f32('pitch'), _i32('loopCount'), _u8('flags'),
    _f32('offset3dDistance'), _f32('triggerChancePercent'), _f32('triggerDelayMin'), _f32('triggerDelayMax'),
    _quantization, _guid('controlParameter'), _f32('autopitchReference'), _f32('initialSeekPosition'),
    _i32('maxPolyphony'), _routable, _i32('polyphonyLimitBehavior'),
    _u32('leftTrimOffset', since: 0x47), _f32('initialSeekPercent', since: 0x48),
    _f32('autopitchAtMinimum', since: 0x50),
  ],
  'WAIB': [_guid('guid'), _u32('legacyLoadingMode', until: 0x46), _guid('waveform')],
  'MUIB': [_guid('guid')],
  'SPIB': [
    _guid('guid'), _i32('maxSpawnPolyphony'), _i32('spawnCount'), _f32('spawnIntervalMin'),
    _f32('spawnIntervalMax'), _f32('legacyRange0'), _f32('legacyRange1'),
    _i32('spawnPolyphonyLimitBehavior'), _f32('spawnRate', since: 0x5E),
  ],
  'PRIB': [_guid('guid'), _str('name')],
  'EVIB': [
    _guid('guid'), _guid('event'), _f32('snapshotIntensity'),
    FixedList('parameterStubs', [_u32('stubIndex'), _guid('parameter'), _f32('initialValue')]),
  ],
  'PLST': [_i32('playMode'), _i32('selectionMode'), FixedList('entries', [_guid('instrument'), _f32('weight')])],
  'WAV ': [
    _guid('guid'),
    Sized('', [_i32('soundBankIndex'), _i32('subsoundIndex'), _u32('loadingMode', since: 0x46)]),
  ],
  'SCEF': [
    _guid('guid'), _b8('active'), _guids('targets'),
    _u32('inputChannelLayout', since: 0x4A, until: 0x5B), _guids('modulators', since: 0x53),
  ],
  'VCA ': [_guid('guid'), _guids('strips'), _mixerStrip],
  'VCAB': [_guid('guid'), _guids('strips'), _mixerStrip],
  'SNAB': [
    _guid('guid'), _i32('priority'),
    FixedList('entries', [_u32('id'), _guid('target'), _u32('propertyIndex'), _f32('value')]),
    _b8('blending'), _u32('resolutionMethod'), _f32('intensity'),
  ],
};

/// Every chunk id with a record layout.
Iterable<String> get chunkIds => _layouts.keys;

/// The record layout of chunk [id] at bank [version], or null.
List<Field>? chunkLayout(String id, int version) {
  if (!supportedBankVersions.contains(version)) return null;
  if (id == 'MODU' && version >= 0x55) return null; // a LIST item from 0x55
  if (id == 'MODB' && version < 0x55) return null;
  return _layouts[id];
}

/// The all-defaults record of [layout] at [version] (tests and tools).
Map<String, Object?> defaultRecord(List<Field> layout, int version) {
  Object? value(Field f) => switch (f) {
    P(type: Prim.b8) => false,
    P(type: Prim.f32) => 0.0,
    P(type: Prim.guid) => _zeroGuid,
    P(type: Prim.string) => '',
    P() => 0,
    S(:final fields) || Sized(:final fields) => defaultRecord(fields, version),
    FixedList() || VersionedList() || CountedList() => <Object?>[],
    Blob() => '',
    Switch() => null,
  };
  final m = <String, Object?>{};
  for (final f in layout) {
    if (!f.presentAt(version)) continue;
    if (f is Switch) {
      m.addAll(defaultRecord(f.cases[m[f.on]] ?? f.cases.values.first, version));
    } else if (f.name.isEmpty && (f is S || f is Sized)) {
      m.addAll(value(f) as Map<String, Object?>);
    } else {
      m[f.name] = value(f);
    }
  }
  return m;
}
```

Note: in `MODU`, the `Switch` inside `Sized('body')` is keyed on the outer record's `type`. `defaultRecord` builds the inner map on its own, cannot see that `type`, and falls back to the first case (0, AHDSR). The outer default `type` is also 0, so the two agree. Export it: `export 'src/model/chunks.dart';`.

- [ ] **Step 4: Run them to see them pass**

Run: `cd packages/fmod_bank && dart format . && dart analyze && dart test test/model/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/fmod_bank && git commit -m "fmod_bank: chunk record layouts for bank versions 0x3F and 0x58"
```

### Task 3: `BankModel`: strict tree, round-trip, JSON

**Files:**
- Create: `packages/fmod_bank/lib/src/model/bank_model.dart`
- Test: `packages/fmod_bank/test/model/bank_model_test.dart` and `packages/fmod_bank/test/model_gamedata_test.dart`
- Modify: `packages/fmod_bank/test/support/fev_writer.dart`, adding `record(id, version, map)`, which uses `RecordWriter`.

**Interfaces:**
- Consumes: `chunkLayout`, `RecordReader`/`RecordWriter`, `StringTable.parse`.
- Produces:
  - `sealed class BankNode`, with `BankList(String type, List<BankNode> children)` (`key` = `LIST(type)`), `BankRecord(String id, Map<String, Object?> record)` and `BankRaw(String id, Uint8List body)`.
  - `class BankModel`:
    - `static BankModel parse(Uint8List bytes)`;
    - `int version, compatVersion`;
    - `List<BankNode> children` (FMT, LIST(PROJ), SND …);
    - `BankList get project`;
    - `List<BankNode> collection(String type)` (the items of `LIST(type)` in PROJ, without LCNT, or `[]`);
    - `Map<String, int> recordCounts()` (chunk id → decoded records);
    - `Uint8List toBytes()`;
    - `Map<String, Object?> toJson()`.

**Structure tables** (from `fev_events.py` `ITEM_SCHEMA`/`COLLECTIONS`, L636-669):

```dart
const _itemChildren = <String, List<String>>{
  'IBUS': ['IBSB', 'BUS ', 'LIST(PRPS)'], 'GBUS': ['GBSB', 'BUS ', 'LIST(PRPS)'],
  'RBUS': ['RBSB', 'BUS ', 'LIST(PRPS)'], 'MBUS': ['MBSB', 'BUS ', 'LIST(PRPS)'],
  'BEFF': ['BEFB', 'PMEF', 'LIST(PRPS)'], 'PEFF': ['PEFB', 'PMEF', 'LIST(PRPS)'],
  'SEFF': ['SEFB', 'LIST(PRPS)'], 'EVNT': ['EVTB', 'LIST(PRPS)'],
  'TMLN': ['TLNB', 'LIST(TRNS)', 'CTRO'], 'TRAN': ['TRNB', 'TRTL'], 'PMLO': ['PMLB', 'CTRO'],
  'PARM': ['PRMB', 'LIST(PRPS)'], 'MUIT': ['MUIB', 'PLST', 'INST', 'LIST(PRPS)'],
  'SPIT': ['SPIB', 'PLST', 'INST', 'LIST(PRPS)'], 'PRIT': ['PRIB', 'INST', 'LIST(PRPS)'],
  'EVIT': ['EVIB', 'INST', 'LIST(PRPS)'], 'WAIT': ['WAIB', 'INST', 'LIST(PRPS)'],
  'VCA ': ['VCAB', 'LIST(PRPS)'], 'MODU': ['MODB', 'LIST(PRPS)'], 'SNAP': ['SNAB', 'LIST(PRPS)'],
};
/// Collection LIST type → allowed item keys. An empty allowed list means "must be empty".
const _collectionItems = <String, List<String>>{
  'IBSS': ['LIST(IBUS)'], 'GBSS': ['LIST(GBUS)'], 'RBSS': ['LIST(RBUS)'], 'MBSS': ['LIST(MBUS)'],
  'BEFX': ['LIST(BEFF)'], 'PEFX': ['LIST(PEFF)'], 'SEFX': ['LIST(SEFF)'], 'SCFX': ['SCEF'],
  'VCAS': ['VCA ', 'LIST(VCA )'], 'EVTS': ['LIST(EVNT)'], 'TLNS': ['LIST(TMLN)'], 'PMLS': ['LIST(PMLO)'],
  'PRMS': ['LIST(PARM)'], 'CTRS': ['CTRL'], 'CRVS': ['CURV'], 'MPGS': ['MAP '],
  'MUIS': ['LIST(MUIT)'], 'SPIS': ['LIST(SPIT)'], 'PRIS': ['LIST(PRIT)'], 'EVIS': ['LIST(EVIT)'],
  'WAIS': ['LIST(WAIT)'], 'SNAS': ['LIST(SNAP)'], 'WAVS': ['WAV '], 'MODS': ['MODU', 'LIST(MODU)'],
  'TRNS': ['LIST(TRAN)'], 'PRPS': ['PROP'],
  'EFIS': [], 'LWVS': [], // effect instruments, loose waveforms: never non-empty in S1/S2 (not decoded)
};
```

**Parse rules** (each violation is a `FormatException` naming the bank offset):
1. The file is `RIFF` + u32 size + `FEV `, and 8 + size == file length.
2. Chunks are walked recursively, so a `LIST` body is its type tag plus its children. An odd size is followed by one pad byte, which must be 0. Children must end exactly at their parent's end.
3. Top level: `FMT ` (record) first, which sets the version, and it must be in `supportedBankVersions`. Then `LIST(PROJ)`, then only `SND ` chunks, which are kept raw.
4. PROJ children:
   - a `LIST(x)` must be a known collection;
   - `BNKI` is a record;
   - `SNDH` is raw when empty, else a record;
   - `STDT` is raw: empty, or it must parse with `StringTable.parse`;
   - `STBL` must be empty (raw);
   - anything else fails.
5. Collections:
   - empty, or `LCNT` (a record) then exactly `count` items;
   - each item's key must be allowed;
   - a `LIST(x)` item's child keys must equal `_itemChildren[x]` exactly;
   - an item's own `LIST` children are collections;
   - a `TRTL` of size 0 is raw when the version is ≥ 0x44.
6. SNDH ↔ SND:
   - the number of `sounds` equals the number of SND chunks;
   - each sound lies inside its SND body and ends with it;
   - the bytes before it in the body are zero.
7. Every record chunk is decoded with `chunkLayout(id, version)`. A chunk id with no layout at that version fails.

**JSON:**
- `{"formatVersion": v, "compatVersion": c, "tree": [node…]}`
- A record node is `{"chunk": id, "record": {…}}`.
- A raw node is `{"chunk": id, "size": n}`.
- A list node is `{"list": type, "children": [node…]}`.

- [ ] **Step 1: Write the failing unit tests** (synthetic banks built with `fev_writer.dart` plus `RecordWriter`)

The tests construct a 0x3F bank containing:
- `FMT `;
- `LIST(PROJ)` holding `BNKI`;
- `LIST(EVTS)` with LCNT 1 and one `LIST(EVNT){EVTB, LIST(PRPS){LCNT 1, PROP}}`;
- `LIST(WAVS)` with LCNT 1 and one `WAV `;
- an empty `LIST(EFIS)`;
- `SNDH` pointing at a 4-byte-aligned FSB5 inside `SND `, built with `test/support/fsb5_writer.dart`.

They assert:
- `toBytes()` equals the input;
- `recordCounts()` equals `{'FMT ': 1, 'BNKI': 1, 'LCNT': 3, 'EVTB': 1, 'PROP': 1, 'WAV ': 1, 'SNDH': 1}`;
- `collection('EVTS').single` is a `BankList` with type `EVNT`;
- `toJson()['tree'][0]` equals `{'chunk': 'FMT ', 'record': {'fileVersion': 63, 'compatVersion': 59}}`;
- the same bank rebuilt at version 0x40 fails with a message containing `0x40`;
- an LCNT of 2 over one item fails;
- `LIST(EVNT)` with children `[PRPS, EVTB]` fails;
- an unknown PROJ chunk `ABCD` fails;
- a non-zero pad byte after an odd-size `PEFB` fails;
- a non-empty `LIST(EFIS)` fails;
- truncation (the last byte dropped) fails with a `FormatException`, not a `RangeError`.

- [ ] **Step 2: Run to see them fail**

Run: `cd packages/fmod_bank && dart test test/model/bank_model_test.dart`
Expected: FAIL (no `BankModel`).

- [ ] **Step 3: Implement `bank_model.dart`** per the rules above:
- a recursive `_walk(start, end)` over `ByteData`, which returns raw `(id, type?, bodyStart, bodyEnd, children)`;
- then `_top` → `_project` → `_collection` → `_item` classification, which builds `BankNode`s;
- `toBytes()` re-emits `RIFF`/`LIST`/chunks with sizes and zero pads from the nodes. Records go through `RecordWriter(version, id).write(chunkLayout(id, version)!, record)`.

- [ ] **Step 4: Run the unit tests to see them pass**

Run: `cd packages/fmod_bank && dart format . && dart analyze && dart test test/model/`
Expected: PASS.

- [ ] **Step 5: Write the gamedata test**, tagged `gamedata`, in `test/model_gamedata_test.dart`
- **S1:** every `*.bank` in the install's VFS parses, and `toBytes()` equals the source. The sum of `recordCounts()` over all S1 banks equals the research tally (`audio/fev/summary_s1.txt`, "chunks decoded exactly", minus `STDT`, which stays raw here):

```dart
const s1Counts = {
  'BEFB': 16647, 'BNKI': 30, 'BUS ': 30166, 'CTRL': 16981, 'CTRO': 28241, 'CURV': 16981,
  'EVIB': 275, 'EVTB': 9875, 'FMT ': 30, 'GBSB': 10585, 'IBSB': 9698, 'INST': 17227,
  'LCNT': 18366, 'MAP ': 388, 'MBSB': 9876, 'MODU': 1002, 'MUIB': 791, 'PEFB': 41,
  'PLST': 904, 'PMEF': 16688, 'PMLB': 18366, 'PRIB': 468, 'PRMB': 18366, 'PROP': 18042,
  'RBSB': 7, 'SCEF': 4, 'SEFB': 1465, 'SNAB': 177, 'SNDH': 26, 'SPIB': 113, 'TLNB': 9875,
  'TRNB': 10899, 'TRTL': 10899, 'VCA ': 9, 'WAIB': 15580, 'WAV ': 12405,
};
```

- **S2:** every `*.bank` parses and round-trips byte-exact. Every bank's version is 0x58.

- [ ] **Step 6: Run the gamedata test**

Run: `cd packages/fmod_bank && dart test test/model_gamedata_test.dart`
Expected: PASS.
- If S1 counts differ, the cause must be found: either our decoder or the research tally is wrong. Ledger the finding as a ruling.
- If an S2 bank fails, fix the gate in `chunks.dart` against the bytes, add a unit test for it, and ledger a ruling. The research verified only `204.bank` and `Master Bank.bank` at 0x58.

- [ ] **Step 7: Commit**

```bash
git add packages/fmod_bank && git commit -m "fmod_bank: BankModel — strict RIFF tree, every metadata chunk decoded, byte-exact rebuild"
```

### Task 4: Event resolver

**Files:**
- Create: `packages/fmod_bank/lib/src/model/events.dart`
- Test: `packages/fmod_bank/test/model/events_test.dart` and `packages/fmod_bank/test/events_gamedata_test.dart`

**Interfaces:**
- Consumes:
  - `BankModel` and its nodes;
  - `StringTable?` for paths;
  - `List<Fsb5Sample>?` for sample facts (name, frames = `numSamples`, rate, channels).
- Produces:
  - `class ResolvedEvents {List<Map<String, Object?>> events; List<String> problems; Map<String, int> tally; Map<String, int> instrumentKinds;}`, where `tally` is keyed by `'<kind>|<status>'`;
  - `ResolvedEvents resolveEvents(BankModel bank, {StringTable? strings, List<Fsb5Sample>? samples, String? Function(int subsound)? sampleFile})`.

**Behaviour.** Port `Index`, `Resolver.properties/instrument/bus/event` and `bank_events` from `research/2026-10-10/audio/fev_events.py` L867-1247, with these rules:
- Build per-kind GUID tables, as in `Index`:
  - an item `LIST(x)` is keyed by its body record's `guid`;
  - a bare record (`CTRL`, `CURV`, `MAP `, `MODU`, `WAV `, `VCA `, `SCEF`) is keyed by its own `guid`.
  - CTRL/CURV and PMLO/PARM share GUIDs, so there is one table per kind. A duplicate GUID within one kind is a problem.
- Output keys are camelCase versions of the research's. The event map has these keys:
  - `guid`, `path`, `kind` (`snapshot` | `event` | `nested` | `unnamed`), `referencedBy`;
  - `maxPolyphony`, `priority`, `schedulingMode`, `polyphonyLimitBehavior`, `dopplerScale`, `legacyU8`;
  - `triggerCooldown` (0x58 only);
  - `userProperties`, `inputBus` (not for snapshots), `masterTrack`, `tracks`, `properties`, `parameters`, `timeline`;
  - `status`, which is one of `unresolved`, `waveforms+programmer`, `waveforms`, `programmer`, `no_audio_instruments` or `no_instruments`;
  - `waveformCount`.
- Instruments (`kind` = `single`, `multi`, `scatterer`, `programmer` or `event`):
  - each carries its INST fields, `output`, `properties` and `fades`;
  - a single carries `waveform {guid, fsb, subsound, name, frames, rate, channels, file}`, where `file` comes from `sampleFile(subsound)` and is omitted when null;
  - a multi or scatterer carries a `playlist` of `{weight, instrument}`;
  - a programmer carries `name`;
  - an event instrument carries `snapshotIntensity`, `event` (the nested event, resolved) and `parameterStubs`.
- Curve X:
  - for a controller whose `input` is a timeline, `x` = `xBits`;
  - otherwise `x` = the f32 that `xBits` encodes.
- **Problems** come from the same checks as the research, and are appended as `'<check>: <guid>'` instead of counted.
  - Every check the research ran per event becomes a problem when it fails, except the mixer-bus check, which needs the Master Bank and is skipped.
  - Event-instrument depth > 8, or an event already on the resolution stack, is the problem `'event instrument cycle: <guid>'`, and that branch is `{guid, missing: true}`.
- `kind`: an event is
  - `snapshot` when `EVTB.snapshot` isn't zero;
  - otherwise `event` when strings give it a path;
  - otherwise `nested` when an `EVIB` in this bank references it;
  - otherwise `unnamed`.

- [ ] **Step 1: Write the failing unit tests.** Build one 0x3F synthetic bank (helper in `test/support/event_bank.dart`, reusing Task 3's builders) with:
  - **event A:** timeline with one timelocked single (box 0 + 67200) → WAV → subsound 0. The single has a timeline fade (PROP index 4, CTRL input = the timeline, CURV points with `xBits` 0 and 67200). There is one loop region: TRNB guid == destination == an unnamed marker at 0, start == end == 67200.
  - **event B:** async multi of two singles (weights 1, 1), and a parameter "LangRes Trigger" whose PMLB has one programmer instrument box `[0, 1.00001)`. The programmer's PROP index 0 has a parameter-driven curve, whose `xBits` encode f32 0.5.
  - **event C:** nested. Event A's timeline has an event instrument → C.
  - **snapshot S:** `EVTB.snapshot` set, `inputBus` zero.

  Assertions:
  - A's single `waveform.file` == `sampleFile(0)`;
  - A's fade curve `x` == `[0, 67200]`, and its transition kind is `loop`;
  - B's parameter instrument `start`/`length` are `0.0`/`1.00001` (as f32);
  - B's programmer automation `x` == `0.5`;
  - kinds: A `event`, B `event`, C `nested`, S `snapshot`;
  - `problems` is empty;
  - `tally` matches;
  - breaking the WAV reference adds a problem containing `WAIB.waveform -> WAV`, and the status becomes `unresolved`;
  - an EVIB pointing at its own event gives `event instrument cycle` without a stack overflow.

- [ ] **Step 2: Run to see them fail**

Run: `cd packages/fmod_bank && dart test test/model/events_test.dart`
Expected: FAIL (no `resolveEvents`).

- [ ] **Step 3: Implement `events.dart`** by porting the research resolver under the rules above.

- [ ] **Step 4: Run to see them pass**

Run: `cd packages/fmod_bank && dart format . && dart analyze && dart test test/model/`
Expected: PASS.

- [ ] **Step 5: Gamedata test** (`test/events_gamedata_test.dart`, tagged `gamedata`)
- **S1:** resolve every bank, with strings from `Master Bank.strings.bank` and samples from `FevBank.parse(bytes).fsb?.samples`. Then:
  - problems are empty for every bank;
  - summed `tally` == `{'event|no_instruments': 8, 'event|programmer': 6, 'event|waveforms': 8929, 'event|waveforms+programmer': 461, 'nested|no_instruments': 16, 'nested|waveforms': 208, 'snapshot|no_instruments': 177, 'unnamed|waveforms': 69, 'unnamed|waveforms+programmer': 1}`;
  - summed `instrumentKinds` == `{'single': 15580, 'multi': 791, 'scatterer': 113, 'programmer': 468, 'event': 275}`.
- **S2:** problems are empty for every bank, and the test prints the tally.

Run: `cd packages/fmod_bank && dart test test/events_gamedata_test.dart`
Expected: PASS. A mismatch is investigated and fixed; any deviation is ledgered as a ruling.

- [ ] **Step 6: Commit**

```bash
git add packages/fmod_bank && git commit -m "fmod_bank: event resolver — timelines, parameter sheets, instruments → samples, automation, problems"
```

### Task 5: Slice writes `model.json` and `events.json` per bank

**Files:**
- Modify: `tools/mcsm/lib/src/slice_audio.dart` (`convertBank`) and `tools/mcsm/lib/src/slice_job.dart` (bank asset)
- Test: `tools/mcsm/test/slice_command_test.dart` and `tools/mcsm/test/support/asset_bytes.dart` (a bank fixture with one event)

**Interfaces:**
- Consumes: `BankModel.parse`, `resolveEvents`.
- Produces:
  - `convertBank` returns `({Map json, List<(String, Uint8List)> files, int sampleErrors, String? modelError, int eventProblems})`.
  - `files` gains `model.json` (`BankModel.toJson()`) and `events.json` (`{'events': resolved.events, 'problems': resolved.problems}`).
  - `bank.json` gains `'eventModel': {'events': n, 'tally': {...}, 'problems': n}`, or `'eventModel': {'error': message}`.
  - The slice bank asset becomes `partial` when `sampleErrors > 0 || modelError != null || eventProblems > 0`, with those counts in the asset info.

- [ ] **Step 1: Write the failing tests**
  1. A Master Bank fixture with one event, whose single plays subsound 0 of its FSB5. Use `asset_bytes.dart`, which builds the bank with `fmod_bank`'s `RecordWriter`; `tools/mcsm` already depends on `fmod_bank`. Assert that:
     - `audio/banks/Master Bank/events.json` has `events[0].timeline.instruments[0].instrument.waveform.file` == the sample file written for subsound 0;
     - `model.json`'s `formatVersion` == 63.
  2. The same bank with its `LIST(PROJ)` holding an unknown chunk `ABCD`. Assert that:
     - samples are still written;
     - the asset is `partial` with `modelError`;
     - the exit code is 1.

- [ ] **Step 2: Run to see them fail**

Run: `cd tools/mcsm && dart test test/slice_command_test.dart`
Expected: FAIL. `events.json` is missing, and the second test's status is `converted`.

- [ ] **Step 3: Implement.** In `convertBank`, after the samples:

```dart
  String? modelError;
  var eventProblems = 0;
  final fileOf = <int, String>{
    for (final e in samples)
      if (e['file'] != null) e['index'] as int: e['file'] as String,
  };
  try {
    final model = BankModel.parse(bytes);
    final resolved = resolveEvents(model, strings: strings, samples: fsb?.samples, sampleFile: (i) => fileOf[i]);
    eventProblems = resolved.problems.length;
    files
      ..add(('model.json', utf8.encode(_json(model.toJson()))))
      ..add(('events.json', utf8.encode(_json({'events': resolved.events, 'problems': resolved.problems}))));
    eventModel = {'events': resolved.events.length, 'tally': resolved.tally, 'problems': eventProblems};
  } on FormatException catch (e) {
    modelError = e.message;
    eventModel = {'error': e.message};
  }
```

`_json` is `const JsonEncoder.withIndent(' ').convert`, the same as the slice job. In `slice_job.dart`'s bank asset, the `partial` condition and info extend to `modelError`/`eventProblems`.

- [ ] **Step 4: Run to see them pass**

Run: `cd tools/mcsm && dart format . && dart analyze && dart test`
Expected: PASS (all tool tests).

- [ ] **Step 5: Commit**

```bash
git add tools/mcsm && git commit -m "mcsm slice: per-bank model.json and events.json; model errors and event problems count as failed"
```

### Task 6: Sweep, slice run, docs

**Files:**
- Create: `docs/reports/2026-10-10-sp2g-bank-events.md` and `docs/memory/status-sp2g.md`
- Modify: `docs/formats/fmod-bank.md` (the Dart implementation and any rulings from Tasks 3–4), `CLAUDE.md` (memory index) and `packages/fmod_bank/lib/fmod_bank.dart` (library doc)

- [ ] **Step 1: Full test suites**

Run: `cd packages/fmod_bank && dart test > $SCRATCH/fmod.log 2>&1; tail -3 $SCRATCH/fmod.log` and `cd tools/mcsm && dart test`
Expected: all pass, gamedata included.

- [ ] **Step 2: Treehouse slice from clean**

Run: `rm -rf /Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse` as its own command, then `cd tools/mcsm && MCSM_DATA=/Volumes/external/mcsm-data dart run bin/mcsm.dart slice /Users/nk2/Desktop/mcsm/s1 adv_forestTreehouse.scene`.

Expected:
- `2750 converted, 0 failed`;
- each of the 4 bank directories has `model.json` and `events.json` with `problems: []`;
- a spot check of `Water_Jump_Out` in `101/events.json` shows one timelocked single at 0, length 67,200, whose `waveform.file` is the sample `sfx_water_jump_out`.

- [ ] **Step 3: Write the report, memory and format doc updates.** The report covers counts per season, the rebuild proof, the slice run, rulings and what remains unknown (`fmod-bank.md` "Still unknown"). Then commit:

```bash
git add docs CLAUDE.md packages/fmod_bank/lib/fmod_bank.dart && git commit -m "SP2g: report, status memory, format doc"
```
