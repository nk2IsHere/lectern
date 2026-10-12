// Engine objects in Lua (REPORT-engine Q3, Q4): cached ScriptObject tables,
// Symbol and Vector3 userdata, and typed property values.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';

import 'containers.dart';

// --- Symbols ----------------------------------------------------------------

const int _poly = 0x42F0E1EBA9EA3693;

final List<int> _crcTable = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0 ? (crc << 1) ^ _poly : crc << 1;
  }
  return crc;
}, growable: false);

/// CRC-64 continued over [s]'s bytes (code units 0–255), ASCII-lowercased
/// (0x64a620; `Symbol::Concat` 0x43a710 continues from [crc]).
int crcContinue(int crc, String s) {
  for (var i = 0; i < s.length; i++) {
    var b = s.codeUnitAt(i) & 0xFF;
    if (b >= 0x41 && b <= 0x5A) b += 0x20;
    crc = _crcTable[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}

/// The Symbol of a Lua byte string.
int symbolOfLua(String s) => crcContinue(0, s);

/// [v] as 16 lowercase hex digits.
String hex64(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') +
    (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

int _parseHex64(String s) =>
    (int.parse(s.substring(0, 8), radix: 16) << 32) |
    int.parse(s.substring(8), radix: 16);

/// A Dart (UTF-16) string as a Lua byte string (its UTF-8 bytes).
String luaString(String s) => latin1.decode(utf8.encode(s));

/// A Symbol userdata's payload.
final class SymbolValue {
  const SymbolValue(this.crc);
  final int crc;
}

/// Symbol userdata (`SymbolMetaTable`): a new userdata per push.
class SymbolType {
  SymbolType(this.vm) {
    meta
      ..set(
        '__eq',
        LuaNative((L) {
          L.push(luaToSymbol(L.arg(1)) == luaToSymbol(L.arg(2)));
          return 1;
        }, '__eq'),
      )
      ..set(
        '__concat',
        LuaNative((L) {
          final a = L.arg(1);
          if (a is! LuaUserdata || a.payload is! SymbolValue) {
            L.argError(1, 'userdata expected, got ${luaTypeName(a)}');
          }
          final b = L.arg(2);
          final text = b is String
              ? b
              : b is double
              ? numberToString(b, vm.profile)
              : '';
          L.push(push(crcContinue((a.payload as SymbolValue).crc, text)));
          return 1;
        }, '__concat'),
      )
      ..set(
        '__tostring',
        LuaNative((L) {
          final crc = luaToSymbol(L.arg(1));
          L.push('symbol: "${BigInt.from(crc).toUnsigned(64)}"');
          return 1;
        }, '__tostring'),
      );
  }

  final LuaVm vm;
  final meta = LuaTable();

  LuaUserdata push(int crc) => LuaUserdata(SymbolValue(crc))..metatable = meta;

  /// `LuaToSymbol` (0x515240): a string or number → its Symbol; a Symbol →
  /// itself; anything else → the empty Symbol.
  int luaToSymbol(Object? v) => switch (v) {
    String s => symbolOfLua(s),
    double d => symbolOfLua(numberToString(d, vm.profile)),
    LuaUserdata(payload: SymbolValue(:final crc)) => crc,
    _ => 0,
  };

  bool isSymbol(Object? v) => v is LuaUserdata && v.payload is SymbolValue;
}

// --- Vector3 ----------------------------------------------------------------

/// Vector3 userdata (metatable "Vector3"): mutable float32 x, y, z.
class VectorType {
  VectorType(this.vm) {
    Float32List vec(LuaThread L, int i) {
      final v = of(L.arg(i));
      if (v == null) {
        L.argError(i, 'Vector3 expected, got ${luaTypeName(L.arg(i))}');
      }
      return v;
    }

    meta
      ..set(
        '__index',
        LuaNative((L) {
          final v = vec(L, 1);
          final i = const {'x': 0, 'y': 1, 'z': 2}[L.arg(2)];
          L.push(i == null ? null : v[i].toDouble());
          return 1;
        }, '__index'),
      )
      ..set(
        '__newindex',
        LuaNative((L) {
          final v = vec(L, 1);
          final i = const {'x': 0, 'y': 1, 'z': 2}[L.arg(2)];
          if (i != null) {
            final n = L.arg(3);
            v[i] = n is double ? n : 0;
          }
          return 0;
        }, '__newindex'),
      )
      ..set(
        '__add',
        LuaNative((L) {
          final a = vec(L, 1), b = vec(L, 2);
          L.push(push(a[0] + b[0], a[1] + b[1], a[2] + b[2]));
          return 1;
        }, '__add'),
      )
      ..set(
        '__sub',
        LuaNative((L) {
          final a = vec(L, 1), b = vec(L, 2);
          L.push(push(a[0] - b[0], a[1] - b[1], a[2] - b[2]));
          return 1;
        }, '__sub'),
      )
      ..set(
        '__unm',
        LuaNative((L) {
          final a = vec(L, 1);
          L.push(push(-a[0], -a[1], -a[2]));
          return 1;
        }, '__unm'),
      )
      ..set(
        '__mul',
        LuaNative((L) {
          final a = of(L.arg(1)), b = of(L.arg(2));
          if (a != null && b != null) {
            L.push(f32(a[0] * b[0] + a[1] * b[1] + a[2] * b[2]));
          } else if (a != null) {
            final s = L.checkNumber(2);
            L.push(push(a[0] * s, a[1] * s, a[2] * s));
          } else {
            final s = L.checkNumber(1);
            final v = vec(L, 2);
            L.push(push(v[0] * s, v[1] * s, v[2] * s));
          }
          return 1;
        }, '__mul'),
      )
      ..set(
        '__eq',
        LuaNative((L) {
          final a = of(L.arg(1)), b = of(L.arg(2));
          if (a == null || b == null) {
            L.push(false);
          } else {
            final dx = a[0] - b[0], dy = a[1] - b[1], dz = a[2] - b[2];
            L.push(dx * dx + dy * dy + dz * dz < 1e-8);
          }
          return 1;
        }, '__eq'),
      )
      ..set(
        '__tostring',
        LuaNative((L) {
          final v = vec(L, 1);
          String f(double x) => cFormatF(x, 6, vm.profile);
          L.push('${f(v[0])},${f(v[1])},${f(v[2])}');
          return 1;
        }, '__tostring'),
      );
  }

  final LuaVm vm;
  final meta = LuaTable();

  LuaUserdata push(double x, double y, double z) =>
      LuaUserdata(Float32List.fromList([x, y, z]))..metatable = meta;

  /// The components of a Vector3 userdata, or null.
  Float32List? of(Object? v) =>
      v is LuaUserdata &&
          v.payload is Float32List &&
          identical(v.metatable, meta)
      ? v.payload as Float32List
      : null;
}

// --- Object tables -----------------------------------------------------------

/// One Lua table per engine object (map 0xdd5944): `{__ScriptObject = ud}`,
/// identity-stable until the object dies.
class ObjectCache {
  final _tables = Map<Object, LuaTable>.identity();

  /// The object's table, created with [fields] and [meta] on first push.
  LuaTable push(
    Object obj, {
    Map<String, Object?> fields = const {},
    LuaTable? meta,
  }) => _tables.putIfAbsent(obj, () {
    final t = LuaTable()..set('__ScriptObject', LuaUserdata(obj));
    fields.forEach(t.set);
    t.metatable = meta;
    return t;
  });

  /// `LuaToScriptObject` (0x514e90): a table's `__ScriptObject` (rawget).
  Object? objectOf(Object? v) {
    if (v is! LuaTable) return null;
    final ud = v.get('__ScriptObject');
    return ud is LuaUserdata ? ud.payload : null;
  }

  LuaTable? tableOf(Object obj) => _tables[obj];

  /// The object died: its table loses `__ScriptObject` and `mProps`.
  void kill(Object obj) {
    final t = _tables.remove(obj);
    t?.set('__ScriptObject', null);
    t?.set('mProps', null);
  }
}

/// A resource handle (HOI): the file's Symbol and its name when known.
final class HandleRef {
  HandleRef(this.crc, [this.file]) : owner = null;

  /// An in-memory resource owned by an engine object (an agent's props).
  HandleRef.owned(this.crc, this.file, Object this.owner);

  final int crc;
  final String? file;
  final Object? owner;

  /// The extension (no dot), lowercased, or ''.
  String get ext {
    final f = file;
    if (f == null || !f.contains('.')) return '';
    return f.substring(f.lastIndexOf('.') + 1).toLowerCase();
  }
}

/// Property reads and writes behind a PropertySet handle table.
abstract interface class PropertyBinding {
  /// The key's value as Lua sees it, or null.
  Object? get(HandleRef set, Object? key);

  /// Writes [value] (converted to the key's type); a no-op on failure.
  void set(HandleRef set, Object? key, Object? value);
}

// --- C string parsing (atoi/atof, MSVC CRT) -----------------------------------

final _atofRe = RegExp(
  r'^[ \t\n\v\f\r]*([+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?)',
);
final _atoiRe = RegExp(r'^[ \t\n\v\f\r]*([+-]?\d+)');

/// `atof`: the longest numeric prefix, else 0.
double cAtof(String s) {
  final m = _atofRe.firstMatch(s);
  return m == null ? 0 : double.parse(m[1]!);
}

/// `atoi`: the longest integer prefix, clamped to int32, else 0.
int cAtoi(String s) {
  final m = _atoiRe.firstMatch(s);
  if (m == null) return 0;
  final v = BigInt.parse(m[1]!);
  if (v > BigInt.from(0x7fffffff)) return 0x7fffffff;
  if (v < BigInt.from(-0x80000000)) return -0x80000000;
  return v.toInt();
}

// --- The object layer -----------------------------------------------------------

/// Engine objects in one VM: the cache, Symbol and Vector3 types, handle
/// tables and typed values (`PushTypedValue` 0x518af0, `LuaToTypedValue`
/// 0x5196e0).
class LuaObjects {
  LuaObjects(this.vm, {String Function(int id)? langText})
    : _langText = langText ?? ((id) => '$id') {
    symbols = SymbolType(vm);
    vectors = VectorType(vm);
    scriptObjectMeta.set(
      '__tostring',
      LuaNative((L) {
        final o = cache.objectOf(L.arg(1));
        L.push(switch (o) {
          HandleRef(:final crc) =>
            '"Cached Object: ${BigInt.from(crc).toUnsigned(64)}"',
          null => '"unknown script object"',
          _ => '"T3 Object"',
        });
        return 1;
      }, '__tostring'),
    );
    propertySetMeta
      ..set(
        '__index',
        LuaNative((L) {
          final h = cache.objectOf(L.arg(1));
          L.push(h is HandleRef ? properties?.get(h, L.arg(2)) : null);
          return 1;
        }, '__index'),
      )
      ..set(
        '__newindex',
        LuaNative((L) {
          final h = cache.objectOf(L.arg(1));
          if (h is HandleRef) properties?.set(h, L.arg(2), L.arg(3));
          return 0;
        }, '__newindex'),
      );
  }

  final LuaVm vm;
  final String Function(int id) _langText;
  final cache = ObjectCache();
  late final SymbolType symbols;
  late final VectorType vectors;
  final scriptObjectMeta = LuaTable();
  final propertySetMeta = LuaTable();

  /// Wired by the property store (PropertySet handle `__index`/`__newindex`).
  PropertyBinding? properties;

  /// An embedded PropertySet value's handle table (rule 10), from the
  /// session.
  Object? Function(Map value)? embeddedSet;

  final _handles = <int, HandleRef>{};

  /// The handle object for [crc] (one per resource).
  HandleRef handleRef(int crc, [String? file]) =>
      _handles.putIfAbsent(crc, () => HandleRef(crc, file));

  /// The handle's Lua table: PropertySet handles get the PropertySet
  /// metatable, others the ScriptObject one.
  LuaTable handleTable(HandleRef h) =>
      cache.push(h, meta: h.ext == 'prop' ? propertySetMeta : scriptObjectMeta);

  HandleRef? handleOf(Object? v) {
    final o = cache.objectOf(v);
    return o is HandleRef ? o : null;
  }

  /// Called with a description when a value doesn't have its type's shape.
  void Function(String)? onBadValue;

  /// Engine → Lua, by the key's type. A value that doesn't fit its type is
  /// reported and pushed as a generic ScriptObject table.
  Object? pushTyped(String type, Object? json) {
    try {
      return _pushTyped(type, json);
    } on TypeError catch (e) {
      onBadValue?.call('$type value $json: $e');
      return json == null ? null : cache.push(json, meta: scriptObjectMeta);
    }
  }

  Object? _pushTyped(String type, Object? json) {
    if (json == null) return null;
    switch (type) {
      case 'int32' ||
          'uint32' ||
          'int' ||
          'int8' ||
          'uint8' ||
          'int16' ||
          'uint16' ||
          'long':
        return (json as num).toDouble();
      case 'float' || 'double':
        return f32((json as num).toDouble());
      case 'bool':
        return json as bool;
      case 'String':
        return luaString(json as String);
      case 'LanguageResProxy':
        return luaString(_langText(((json as Map)['mID'] as num).toInt()));
      case 'Vector3':
        final l = json as List;
        return vectors.push(_d(l[0]), _d(l[1]), _d(l[2]));
      case 'Vector2':
        final l = json as List;
        return LuaTable()
          ..set('x', _d(l[0]))
          ..set('y', _d(l[1]));
      case 'Color':
        final l = json as List;
        return LuaTable()
          ..set('r', _d(l[0]))
          ..set('g', _d(l[1]))
          ..set('b', _d(l[2]))
          ..set('a', _d(l[3]));
      case 'Quaternion':
        final l = json as List;
        return LuaTable()
          ..set('x', _d(l[0]))
          ..set('y', _d(l[1]))
          ..set('z', _d(l[2]))
          ..set('w', _d(l[3]));
      case 'Symbol':
        // The chore engine's short form: a name, or 16 hex digits.
        if (json is String) {
          return symbols.push(
            RegExp(r'^[0-9a-f]{16}$').hasMatch(json)
                ? _parseHex64(json)
                : symbolOfLua(json),
          );
        }
        return symbols.push(_parseHex64((json as Map)[r'$sym'] as String));
    }
    if (type == 'PropertySet' && json is Map) return embeddedSet?.call(json);
    if (isContainerType(type) && (json is List || json is Map)) {
      // A new container table per push, over the value in place.
      return LuaTable()
        ..set('__ScriptObject', LuaUserdata(ContainerRef(type, json)))
        ..metatable = scriptObjectMeta;
    }
    if (type.startsWith('TRange')) {
      final m = json as Map;
      return LuaTable()
        ..set('min', _d(m['min']))
        ..set('max', _d(m['max']));
    }
    if (type.startsWith('ScriptEnum:')) {
      return luaString((json as Map)['mCurValue'] as String);
    }
    if (type.startsWith('Handle<') && json is String) {
      // The chore engine's short form: the file name.
      return json.isEmpty
          ? null
          : handleTable(handleRef(symbolOfLua(json), json));
    }
    if (type.startsWith('Handle<')) {
      final m = json as Map;
      final crc = _parseHex64(m[r'$handle'] as String);
      return crc == 0
          ? null
          : handleTable(handleRef(crc, m['file'] as String?));
    }
    if (json is Map && json.containsKey('mVal') && json.length <= 3) {
      return (json['mVal'] as num).toDouble(); // an int enum (EnumBase)
    }
    // Anything else: a generic ScriptObject table over the value.
    return cache.push(json, meta: scriptObjectMeta);
  }

  static double _d(Object? v) => f32((v as num?)?.toDouble() ?? 0);

  /// Lua → engine, converted to the key's existing [type]; `(false, null)`
  /// writes nothing.
  (bool, Object?) toTyped(String type, Object? lua) {
    const fail = (false, null);
    final isInt = const {
      'int32',
      'uint32',
      'int',
      'int8',
      'uint8',
      'int16',
      'uint16',
      'long',
    }.contains(type);
    final isFloat = type == 'float' || type == 'double';
    switch (lua) {
      case double n:
        if (isFloat) return (true, f32(n));
        if (isInt) return (true, numberToInt(n, LuaProfile.gameApp));
        if (type == 'String') return (true, numberToString(n, vm.profile));
        return fail;
      case bool b:
        return type == 'bool' ? (true, b) : fail;
      case String s:
        if (isInt) return (true, cAtoi(s));
        if (isFloat) return (true, f32(cAtof(s)));
        if (type == 'bool') {
          return (
            true,
            const {'true', '1', 'True', 'TRUE', 't', 'T'}.contains(s),
          );
        }
        if (type == 'String') return (true, s);
        if (type == 'Symbol') return (true, {r'$sym': hex64(symbolOfLua(s))});
        if (type == 'Vector3' || type == 'Vector2') {
          final parts = s.split(',');
          final n = type == 'Vector3' ? 3 : 2;
          return (
            true,
            [
              for (var i = 0; i < n; i++)
                i < parts.length ? f32(cAtof(parts[i])) : 0.0,
            ],
          );
        }
        if (type.startsWith('Handle<')) {
          return (true, {r'$handle': hex64(symbolOfLua(s)), 'file': s});
        }
        return fail;
      case LuaUserdata u:
        final v = vectors.of(u);
        if (v != null) {
          return type == 'Vector3'
              ? (true, [v[0].toDouble(), v[1].toDouble(), v[2].toDouble()])
              : fail;
        }
        if (u.payload is SymbolValue) {
          return type == 'Symbol'
              ? (true, {r'$sym': hex64((u.payload as SymbolValue).crc)})
              : fail;
        }
        return fail;
      case LuaTable t:
        final h = handleOf(t);
        if (h != null) {
          if (type.startsWith('Handle<')) {
            return (true, {r'$handle': hex64(h.crc), 'file': ?h.file});
          }
          if (type == 'AnimOrChore') {
            final anim = h.ext == 'anm';
            Object handle(bool on) => on
                ? {r'$handle': hex64(h.crc), 'file': ?h.file}
                : {r'$handle': '0000000000000000'};
            return (
              true,
              {
                r'$type': 'AnimOrChore',
                'mhAnim': handle(anim),
                'mhChore': handle(!anim),
              },
            );
          }
          return fail;
        }
        double g(String k) => f32((t.get(k) as double?) ?? 0);
        switch (type) {
          case 'Vector3':
            return (true, [g('x'), g('y'), g('z')]);
          case 'Vector2':
            return (true, [g('x'), g('y')]);
          case 'Color':
            return (true, [g('r'), g('g'), g('b'), g('a')]);
        }
        if (type.startsWith('TRange')) {
          return (true, {r'$type': type, 'min': g('min'), 'max': g('max')});
        }
        return fail;
      default:
        return fail;
    }
  }
}
