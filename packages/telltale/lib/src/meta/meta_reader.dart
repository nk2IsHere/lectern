import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import 'codecs.dart';
import 'registry.dart';
import 'type_name.dart';
import 'value.dart';

/// Reads MetaStream values from a section (docs/formats/narrative.md, serialization rules).
class MetaReader {
  MetaReader(
    this.bytes,
    this.reg, {
    this.source = '?',
    Map<String, int>? fileVersions,
  }) : _bd = ByteData.sublistView(bytes),
       fileVersions = fileVersions ?? const {} {
    registerCoreCodecs();
  }
  final Uint8List bytes;
  final MetaTypeRegistry reg;
  final String source;

  /// Type name → version CRC from the file's class table (checked against descriptors).
  final Map<String, int> fileVersions;
  final ByteData _bd;
  int pos = 0;
  int get end => bytes.length;

  Never fail(String msg, [int? at]) =>
      throw TelltaleFormatError(msg, source: source, offset: at ?? pos);

  /// [type]'s [version] has no reader layout here ([supported] says which).
  Never unsupported(String type, Object? version, String supported) =>
      throw UnsupportedVersionError(
        type,
        version,
        supported,
        source: source,
        offset: pos,
      );

  void need(int n) {
    if (n < 0 || pos + n > bytes.length) {
      fail('unexpected end of data (need $n bytes)');
    }
  }

  int u8() {
    need(1);
    return bytes[pos++];
  }

  int u16() {
    need(2);
    final v = _bd.getUint16(pos, Endian.little);
    pos += 2;
    return v;
  }

  int u32() {
    need(4);
    final v = _bd.getUint32(pos, Endian.little);
    pos += 4;
    return v;
  }

  int i32() {
    need(4);
    final v = _bd.getInt32(pos, Endian.little);
    pos += 4;
    return v;
  }

  int u64() {
    need(8);
    final v = _bd.getUint64(pos, Endian.little);
    pos += 8;
    return v;
  }

  double f32() {
    need(4);
    final v = _bd.getFloat32(pos, Endian.little);
    pos += 4;
    return v;
  }

  /// A float32 as a double, or [MetaF32Bits] when it is a NaN (keeps the payload bits).
  Object f32Value() {
    need(4);
    final bits = _bd.getUint32(pos, Endian.little);
    if (bits & 0x7f800000 == 0x7f800000 && bits & 0x007fffff != 0) {
      pos += 4;
      return MetaF32Bits(bits);
    }
    return f32();
  }

  double f64() {
    need(8);
    final v = _bd.getFloat64(pos, Endian.little);
    pos += 8;
    return v;
  }

  /// A copy of the next [n] bytes.
  Uint8List rawBytes(int n) {
    need(n);
    final v = Uint8List.fromList(Uint8List.sublistView(bytes, pos, pos + n));
    pos += n;
    return v;
  }

  bool boolean() {
    final c = u8();
    if (c == 0x31) return true;
    if (c == 0x30) return false;
    fail('bad bool byte 0x${c.toRadixString(16)}', pos - 1);
  }

  Uint8List _stringBytes() {
    final n = u32();
    if (n > end - pos) fail('string length $n past end', pos - 4);
    final b = Uint8List.sublistView(bytes, pos, pos + n);
    pos += n;
    return b;
  }

  /// A String as text: UTF-8 when valid, otherwise latin1.
  String string() {
    final b = _stringBytes();
    try {
      return utf8.decode(b);
    } on FormatException {
      return latin1.decode(b);
    }
  }

  /// A String value: text when valid UTF-8 (strings are UTF-8 on disk), otherwise
  /// [MetaRawString] holding the exact bytes.
  Object stringValue() {
    final b = _stringBytes();
    try {
      return utf8.decode(b);
    } on FormatException {
      return MetaRawString(Uint8List.fromList(b));
    }
  }

  /// `u32 size` (including itself) then [body]; the body must end exactly at the block end.
  T block<T>(T Function() body, String what) {
    final start = pos;
    final size = u32();
    if (size < 4 || start + size > end) {
      fail('$what: bad block size $size', start);
    }
    final v = body();
    if (pos != start + size) {
      fail(
        '$what: block end mismatch (at $pos, expected ${start + size})',
        start,
      );
    }
    return v;
  }

  int _int(String t) {
    final (size, signed) = intrinsicInts[t]!;
    need(size);
    final v = switch ((size, signed)) {
      (1, true) => _bd.getInt8(pos),
      (1, false) => _bd.getUint8(pos),
      (2, true) => _bd.getInt16(pos, Endian.little),
      (2, false) => _bd.getUint16(pos, Endian.little),
      (4, true) => _bd.getInt32(pos, Endian.little),
      (4, false) => _bd.getUint32(pos, Endian.little),
      _ => _bd.getUint64(pos, Endian.little),
    };
    pos += size;
    return v;
  }

  /// Maximum value nesting; deeper input is malformed (and would overflow the stack).
  static const maxDepth = 200;
  int _depth = 0;

  Object? read(String type) {
    if (++_depth > maxDepth) {
      fail('nesting deeper than $maxDepth at type "$type"');
    }
    try {
      return _read(type);
    } finally {
      _depth--;
    }
  }

  Object? _read(String type) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t)) {
      final v = _int(t);
      return intrinsicInts[t]!.$1 == 8 && !intrinsicInts[t]!.$2
          ? MetaU64(v)
          : v;
    }
    switch (t) {
      case 'float':
        return f32Value();
      case 'double':
        return f64();
      case 'bool':
        return boolean();
      case 'String':
        return stringValue();
      case 'Symbol':
        return MetaSymbol(u64());
      case 'Flags':
        return u32();
      case 'EnumBase':
      case 'KeyframedValueInterface':
        return null;
    }
    final n = mathFloats[t];
    if (n != null) return [for (var i = 0; i < n; i++) f32Value()];
    final custom = customCodecs[t];
    if (custom != null) return custom.read(this, t);
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock') return MetaHandle(u64());
      if (listContainers.contains(base)) {
        final c = u32();
        if (c > end - pos) fail('$t: count $c past end', pos - 4);
        return [for (var i = 0; i < c; i++) read(args.first)];
      }
      if (mapContainers.contains(base)) {
        final c = u32();
        if (c > end - pos) fail('$t: count $c past end', pos - 4);
        return MetaMap([
          for (var i = 0; i < c; i++) (read(args[0]), read(args[1])),
        ]);
      }
      if (base == 'SArray') {
        return [for (var i = 0; i < int.parse(args[1]); i++) read(args[0])];
      }
    }
    return readClass(t);
  }

  MetaObject readClass(String type) {
    final t = normType(type);
    final want = reg.versionOf(t), have = fileVersions[t];
    final alternate = want != null && have != null && want != have
        ? reg.alternateMembers(t, have)
        : null;
    final members = alternate ?? reg.membersOf(t);
    if (members == null) fail('unknown type "$t"');
    if (alternate == null && want != null && have != null && want != have) {
      fail(
        'version mismatch for $t: file 0x${have.toRadixString(16)}, descriptor 0x${want.toRadixString(16)}',
      );
    }
    final o = MetaObject(t, version: alternate == null ? null : have);
    for (final m in members) {
      if (!m.serialized) continue;
      o.fields[m.name] = reg.isBlocked(m.type, m.flags)
          ? block(() => read(m.type), '$t.${m.name}')
          : read(m.type);
    }
    postCodecs[t]?.read(this, o);
    return o;
  }
}
