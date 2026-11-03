import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';
import 'codecs.dart';
import 'registry.dart';
import 'type_name.dart';
import 'value.dart';

/// Mirror of [MetaReader]: serializes a value tree back to MetaStream bytes.
class MetaWriter {
  MetaWriter(this.reg) {
    registerCoreCodecs();
  }
  final MetaTypeRegistry reg;
  Uint8List _buf = Uint8List(1024);
  int _len = 0;

  void _ensure(int n) {
    if (_len + n <= _buf.length) return;
    var cap = _buf.length * 2;
    while (cap < _len + n) {
      cap *= 2;
    }
    _buf = Uint8List(cap)..setRange(0, _len, _buf);
  }

  ByteData get _bd => ByteData.sublistView(_buf);

  void u8(int v) {
    _ensure(1);
    _buf[_len++] = v;
  }

  void u16(int v) {
    _ensure(2);
    _bd.setUint16(_len, v, Endian.little);
    _len += 2;
  }

  void u32(int v) {
    _ensure(4);
    _bd.setUint32(_len, v, Endian.little);
    _len += 4;
  }

  void i32(int v) {
    _ensure(4);
    _bd.setInt32(_len, v, Endian.little);
    _len += 4;
  }

  void u64(int v) {
    _ensure(8);
    _bd.setUint64(_len, v, Endian.little);
    _len += 8;
  }

  void f32(double v) {
    _ensure(4);
    _bd.setFloat32(_len, v, Endian.little);
    _len += 4;
  }

  /// Writes a double as float32, or the exact bits of a [MetaF32Bits].
  void f32Value(Object? v) {
    if (v is MetaF32Bits) return u32(v.bits);
    f32(v is double ? v : _bad('float', v));
  }

  void f64(double v) {
    _ensure(8);
    _bd.setFloat64(_len, v, Endian.little);
    _len += 8;
  }

  void boolean(bool v) => u8(v ? 0x31 : 0x30);

  void string(String s) {
    final b = utf8.encode(s);
    u32(b.length);
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  void bytes(Uint8List b) {
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  void block(void Function() body) {
    final start = _len;
    u32(0);
    body();
    _bd.setUint32(start, _len - start, Endian.little);
  }

  Uint8List takeBytes() =>
      Uint8List.fromList(Uint8List.sublistView(_buf, 0, _len));

  Never _bad(String t, Object? v) => throw TelltaleFormatError(
    'cannot write ${v.runtimeType} as $t',
    source: 'MetaWriter',
  );

  void _int(String t, Object? v) {
    final (size, signed) = intrinsicInts[t]!;
    final x = v is MetaU64 ? v.value : (v is int ? v : _bad(t, v));
    _ensure(size);
    switch ((size, signed)) {
      case (1, _):
        _bd.setUint8(_len, x & 0xff);
      case (2, _):
        _bd.setUint16(_len, x & 0xffff, Endian.little);
      case (4, true):
        _bd.setInt32(_len, x, Endian.little);
      case (4, false):
        _bd.setUint32(_len, x, Endian.little);
      default:
        _bd.setUint64(_len, x, Endian.little);
    }
    _len += size;
  }

  void write(String type, Object? v) {
    final t = normType(type);
    if (intrinsicInts.containsKey(t)) return _int(t, v);
    switch (t) {
      case 'float':
        return f32Value(v);
      case 'double':
        return f64(v is double ? v : _bad(t, v));
      case 'bool':
        return boolean(v is bool ? v : _bad(t, v));
      case 'String':
        if (v is MetaRawString) {
          u32(v.bytes.length);
          return bytes(v.bytes);
        }
        return string(v is String ? v : _bad(t, v));
      case 'Symbol':
        return u64(v is MetaSymbol ? v.crc : _bad(t, v));
      case 'Flags':
        return u32(v is int ? v : _bad(t, v));
      case 'EnumBase':
      case 'KeyframedValueInterface':
        return;
    }
    final n = mathFloats[t];
    if (n != null) {
      final l = v is List ? v : _bad(t, v);
      for (var i = 0; i < n; i++) {
        f32Value(l[i]);
      }
      return;
    }
    final custom = customCodecs[t];
    if (custom != null) return custom.write(this, t, v);
    final tp = parseTemplate(t);
    if (tp != null) {
      final (base, args) = tp;
      if (base == 'Handle' || base == 'HandleLock') {
        return u64(v is MetaHandle ? v.crc : _bad(t, v));
      }
      if (listContainers.contains(base)) {
        final l = v is List ? v : _bad(t, v);
        u32(l.length);
        for (final e in l) {
          write(args.first, e);
        }
        return;
      }
      if (mapContainers.contains(base)) {
        final m = v is MetaMap ? v : _bad(t, v);
        u32(m.entries.length);
        for (final (k, val) in m.entries) {
          write(args[0], k);
          write(args[1], val);
        }
        return;
      }
      if (base == 'SArray') {
        final l = v is List ? v : _bad(t, v);
        for (final e in l) {
          write(args[0], e);
        }
        return;
      }
    }
    writeClass(v is MetaObject ? v : _bad(t, v));
  }

  void writeClass(MetaObject o) {
    final v = o.version;
    final members =
        (v == null ? null : reg.alternateMembers(o.type, v)) ??
        reg.membersOf(o.type) ??
        _bad(o.type, o);
    for (final m in members) {
      if (!m.serialized) continue;
      final v = o.fields[m.name];
      if (reg.isBlocked(m.type, m.flags)) {
        block(() => write(m.type, v));
      } else {
        write(m.type, v);
      }
    }
    postCodecs[o.type]?.write(this, o);
  }
}
