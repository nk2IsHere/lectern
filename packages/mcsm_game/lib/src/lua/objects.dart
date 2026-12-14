// Engine objects in Lua: cached ScriptObject tables,
// Symbol and Vector3 userdata, and typed property values.
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'containers.dart';
import 'lua_text.dart';

export 'lua_text.dart';

/// Enum types Lua may write by value name, their names in value order
/// from 1: `NavCam::EnumMode` (see formats/telltale/engine-api/walking.md,
/// "NavCams").
const enumNames = <String, List<String>>{
  'NavCam::EnumMode': [
    'eNone',
    'eLookAt',
    'eOrbit',
    'eAnimation_Track',
    'eAnimation_Time',
    'eAnimation_Pos_ProceduralLookAt',
    'eScenePosition',
    'eDynamicConversationCamera',
  ],
};

/// Enum types Lua may write by value name, their names in value order
/// from 0: Text2's alignments (the exe's name tables, formats/telltale/
/// visual/text.md "Wrap and lines").
const enumNamesFrom0 = <String, List<String>>{
  'EnumHTextAlignmentType': [
    'None',
    'Left Justified',
    'Centered',
    'Right Justified',
  ],
  'EnumVTextAlignmentType': ['None', 'Top', 'Middle', 'Bottom'],
};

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
/// as the exe's Symbols; `Symbol::Concat` continues from [crc] (see
/// formats/telltale/archives.md, "TTA4 table").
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

/// [symbolOfLua] of a name looked up again and again (a save bundle's
/// entry names, hashed per entry at every save and every
/// `BundleGetResource`), kept by name: a string's hash is kept in the
/// string, its CRC was made anew per byte each time.
int symbolOfName(String s) => _nameSymbols[s] ??= crcContinue(0, s);
final _nameSymbols = <String, int>{};

/// [v] as 16 lowercase hex digits.
String hex64(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') +
    (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

int _parseHex64(String s) =>
    (int.parse(s.substring(0, 8), radix: 16) << 32) |
    int.parse(s.substring(8), radix: 16);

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

  /// `LuaToSymbol`: a string or number → its Symbol; a Symbol →
  /// itself; anything else → the empty Symbol.
  int luaToSymbol(Object? v) => switch (v) {
    final String s => symbolOfLua(s),
    final double d => symbolOfLua(numberToString(d, vm.profile)),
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

    // `+` and `-` take what [coerce] makes a vector of (Minecraft2.exe's
    // LuaToVector3: Vector(1, 2, 3) + 0.5 is (1.5, 2.5, 3.5)); nil and
    // booleans still raise.
    // alloc: a local function of the constructor, made once
    Float32List operand(LuaThread L, int i) {
      final a = L.arg(i);
      final v = of(a) ?? (a == null || a is bool ? null : coerce?.call(a));
      if (v == null) {
        // alloc: the error's message
        L.argError(i, 'Vector3 expected, got ${luaTypeName(a)}');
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
          final a = operand(L, 1), b = operand(L, 2);
          L.push(push(a[0] + b[0], a[1] + b[1], a[2] + b[2]));
          return 1;
        }, '__add'),
      )
      ..set(
        '__sub',
        LuaNative((L) {
          final a = operand(L, 1), b = operand(L, 2);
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

  /// A non-vector operand of `+` and `-` as a vector, or null (it raises);
  /// set where the exe converts one (the math bindings).
  Float32List? Function(Object? v)? coerce;

  // Filled directly (perf: a list of three boxed doubles per vector).
  LuaUserdata push(double x, double y, double z) => LuaUserdata(
    Float32List(3)
      ..[0] = x
      ..[1] = y
      ..[2] = z,
  )..metatable = meta;

  /// The components of a Vector3 userdata, or null.
  Float32List? of(Object? v) =>
      v is LuaUserdata &&
          v.payload is Float32List &&
          identical(v.metatable, meta)
      ? v.payload as Float32List
      : null;
}

// --- Object tables -----------------------------------------------------------

/// One Lua table per engine object: `{__ScriptObject = ud}`,
/// identity-stable until the object dies.
class ObjectCache {
  final _tables = Map<Object, LuaTable>.identity();

  /// A snapshot of the object → table map, in order.
  void snapWrite(SnapWriter w) => w.map(_tables, w.ref, w.ref);
  void snapRead(SnapReader r) =>
      r.mapInto(_tables, r.ref<Object>, r.ref<LuaTable>);

  /// The object's table, created with [fields] and [meta] on first push.
  LuaTable push(
    Object obj, {
    Map<String, Object?> fields = const {},
    LuaTable? meta,
  }) => _tables[obj] ?? _newTable(obj, fields, meta);

  // The miss apart (perf: a closure and its context per push, hits too).
  LuaTable _newTable(Object obj, Map<String, Object?> fields, LuaTable? meta) {
    final t = LuaTable()..set('__ScriptObject', LuaUserdata(obj));
    fields.forEach(t.set);
    t.metatable = meta;
    return _tables[obj] = t;
  }

  /// `LuaToScriptObject`: a table's `__ScriptObject` (rawget).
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
/// tables and typed values (`PushTypedValue`, `LuaToTypedValue`; see
/// formats/telltale/engine-api/frame.md, "Objects in Lua").
class LuaObjects {
  /// [typedValue]'s answer for a value that converts to nothing.
  static const Object notTyped = _NotTyped();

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

  /// A number read as a vector is (n, n, n) (`EngineRules.numbersAsVectors`),
  /// set when the math bindings are made.
  bool numbersAsVectors = false;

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

  /// Whether a handle's resource loads (from the session); unset, every
  /// named handle does. PushTypedValue's AnimOrChore case pushes a handle
  /// only when its object loads.
  bool Function(String file)? resourceLoads;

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

  /// `LuaToTypedValue`'s HOI case: a handle table whose object
  /// has [type] → a copy of that object as a typed value (from the session).
  Object? Function(String type, Object? lua)? copyObject;

  /// ContainerMetaTable (formats "Containers"): `__index`, a no-op
  /// `__newindex`, `__tostring`. Made at first use; the Lua objects made
  /// with it are [containerMetaObjects] (a snapshot names them so).
  LuaTable get containerMeta => _containerMetaMade ??= () {
    final (t, made) = luaWithBoot(_containerMeta);
    containerMetaObjects = made;
    return t;
  }();
  LuaTable? _containerMetaMade;

  /// The Lua objects [containerMeta] made, in creation order (empty until
  /// it is made).
  List<LuaObject> containerMetaObjects = const [];

  /// Whether [containerMeta] has been made.
  bool get containerMetaMade => _containerMetaMade != null;

  /// A snapshot of the handles by Symbol (the cache is written by its own
  /// codec).
  void snapWrite(SnapWriter w) {
    w.ref(cache);
    w.map(_handles, w.int_, w.ref);
    // The metatables the engine holds (boot tables: their state too).
    w
      ..ref(scriptObjectMeta)
      ..ref(propertySetMeta)
      ..ref(symbols.meta)
      ..ref(vectors.meta)
      ..ref(_containerMetaMade);
  }

  void snapRead(SnapReader r) {
    if (!identical(r.ref<ObjectCache>(), cache)) {
      throw SnapError('the object cache is not the fresh one');
    }
    r.mapInto(_handles, r.int_, r.ref<HandleRef>);
    for (final (t, what) in [
      (scriptObjectMeta, 'ScriptObject'),
      (propertySetMeta, 'PropertySet'),
      (symbols.meta, 'Symbol'),
      (vectors.meta, 'Vector3'),
      (_containerMetaMade, 'container'),
    ]) {
      if (!identical(r.ref<LuaTable?>(), t)) {
        throw SnapError('the $what metatable is not the boot one');
      }
    }
  }

  ContainerRef? _container(Object? v) {
    final o = cache.objectOf(v);
    return o is ContainerRef ? o : null;
  }

  LuaTable _containerMeta() {
    final size = LuaNative((L) {
      final c = _container(L.arg(1));
      if (c == null) return 0;
      L.push(c.length.toDouble());
      return 1;
    }, 'size');
    final insert = LuaNative(_containerInsert, 'insert');
    final iterator = LuaNative(_containerIterator, 'iterator');
    return LuaTable()
      ..set(
        '__index',
        LuaNative((L) {
          final c = _container(L.arg(1));
          if (c == null) return 0;
          final k = L.arg(2);
          var key = k is String ? k : '';
          final nul = key.indexOf('\u0000');
          if (nul >= 0) key = key.substring(0, nul);
          switch (key) {
            case 'size':
              L.push(size);
              return 1;
            case 'insert':
              L.push(insert);
              return 1;
            case 'iterator':
              L.push(iterator);
              return 1;
          }
          if (key.isNotEmpty && c.keyed) {
            if (c.keyType != 'String') {
              onBadValue?.call('${c.type} indexed by the string "$key"');
              L.push(null);
              return 1;
            }
            final e = c.byKey(luaText(key));
            L.push(e == null ? null : pushTyped(c.elementType, e));
            return 1;
          }
          final n = L.toNumber(2) ?? 0;
          final i = n.isNaN || n.abs() >= 2147483648
              ? -2147483648
              : n.truncate();
          if (i == -1 || i >= c.length) {
            L.push(null);
            return 1;
          }
          if (i < -1) {
            if (c.isArray || c.length == 0) {
              onBadValue?.call('${c.type} indexed at $i');
              L.push(null);
              return 1;
            }
            L.push(pushTyped(c.elementType, c.at(0)));
            return 1;
          }
          final e = c.at(i);
          L.push(e == null ? null : pushTyped(c.elementType, e));
          return 1;
        }, '__index'),
      )
      ..set('__newindex', LuaNative((L) => 0, '__newindex'))
      ..set(
        '__tostring',
        LuaNative((L) {
          if (cache.objectOf(L.arg(1)) == null) return 0;
          L.push('"T3 Object"');
          return 1;
        }, '__tostring'),
      );
  }

  /// `c:insert`: a Map takes (key, value), others
  /// (value); no value is the default element; a failed value conversion
  /// inserts nothing; the element at the old size comes back if the size
  /// grew, else nil.
  int _containerInsert(LuaThread L) {
    final c = _container(L.arg(1));
    if (c == null) return 0;
    Object? key;
    if (c.keyed) {
      final (ok, k) = toTyped(c.keyType, L.arg(2));
      // The exe dereferences a NULL key here (a crash).
      if (!ok) L.luaError('container insert: invalid key');
      key = k;
    }
    final valueAt = c.keyed ? 3 : 2;
    final v = L.arg(valueAt);
    final Object? element;
    if (v == null) {
      element = defaultPropValue(c.elementType);
    } else {
      final h = copyObject?.call(c.elementType, v);
      if (h != null) {
        element = h;
      } else {
        final (ok, e) = toTyped(c.elementType, v);
        if (!ok) {
          L.push(null);
          return 1;
        }
        element = e;
      }
    }
    final before = c.length;
    c.insert(element, key: key);
    if (c.length == before) {
      L.push(null);
      return 1;
    }
    final e = c.at(before);
    L.push(e == null ? null : pushTyped(c.elementType, e));
    return 1;
  }

  /// `c:iterator()`: a closure yielding the
  /// element, or (key, value) for a Map, advancing before it returns.
  /// Arrays and Sets go by index (the size re-read each step); a List stays
  /// at its end once past it; a Map follows its current entry.
  int _containerIterator(LuaThread L) {
    final c = _container(L.arg(1));
    if (c == null) return 0;
    final it = ContainerIterator(this, c)
      ..atEnd = c.length == 0 && !c.isArray && !c.isSet
      ..node = c.keyed && c.length > 0 ? c.entries[0] as List : null;
    L.push(
      LuaNative(
        snapFn<LuaCFunction>(it.step, 'objects.containerIter', [it]),
        'container iterator',
      ),
    );
    return 1;
  }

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

  /// An AnimOrChore half's handle when its object loads, else null.
  HandleRef? _loadedHandle(Object? h) {
    final (crc, file) = switch (h) {
      {r'$handle': final String x, 'file': final String f} => (
        _parseHex64(x),
        f.isEmpty ? null : f,
      ),
      {'file': final String f} when f.isNotEmpty => (symbolOfLua(f), f),
      {r'$handle': final String x} => (_parseHex64(x), null),
      final String f when f.isNotEmpty => (symbolOfLua(f), f),
      _ => (0, null),
    };
    if (crc == 0) return null;
    if (file != null && !(resourceLoads?.call(file) ?? true)) return null;
    return handleRef(crc, file);
  }

  Object? _pushTyped(String type, Object? json) {
    if (json == null) return null;
    // AnimOrChore (formats/telltale/engine-api/frame.md, "AnimOrChore"): the
    // handle table of mhChore (+0x4) when its object loads, else of mhAnim
    // (+0x0) when it loads, else nil — so an empty value is nil (Navigate's
    // empty "Player - Run Anim" write is then a no-op) and a widget's
    // "Widget - Chore Show" reaches ChorePlay as the chore.
    if (type == 'AnimOrChore' && json is Map) {
      // Through a method: a local closure here gave every typed push a
      // context (perf).
      final h = _loadedHandle(json['mhChore']) ?? _loadedHandle(json['mhAnim']);
      return h == null ? null : handleTable(h);
    }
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
        ..metatable = containerMeta;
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
    final v = typedValue(type, lua);
    return identical(v, notTyped) ? (false, null) : (true, v);
  }

  /// [toTyped]'s value, or [notTyped] where it gives `(false, null)`.
  Object? typedValue(String type, Object? lua) {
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
      case final double n:
        // alloc: a float key's value, a number as the property holds it
        if (isFloat) return f32(n);
        if (isInt) return numberToInt(n, vm.profile);
        if (type == 'String') return numberToString(n, vm.profile);
        // An enum (EnumBase) takes a number as its value, as it reads as
        // one: S2's Options menu writes its toggles' numbers into the
        // prefs' EnumHBAOPreset and EnumDOFQualityLevel keys (formats/
        // telltale/engine-api/frame.md "Typed values").
        if (type.startsWith('Enum') || type.contains('::Enum')) {
          // alloc: a Lua write into an enum key makes the key's value
          final v = {
            r'$type': type,
            'mVal': numberToInt(n, vm.profile),
            'Baseclass_EnumBase': null,
          };
          return v;
        }
        return notTyped;
      case final bool b:
        return type == 'bool' ? b : notTyped;
      case final String s:
        if (isInt) return cAtoi(s);
        // alloc: a float key's value, a number as the property holds it
        if (isFloat) return f32(cAtof(s));
        if (type == 'bool') {
          return const {'true', '1', 'True', 'TRUE', 't', 'T'}.contains(s);
        }
        if (type == 'String') return luaText(s);
        if (type == 'Symbol') return {r'$sym': hex64(symbolOfLua(s))};
        if (type == 'Vector3' || type == 'Vector2') {
          final parts = s.split(',');
          final n = type == 'Vector3' ? 3 : 2;
          return [
            for (var i = 0; i < n; i++)
              i < parts.length ? f32(cAtof(parts[i])) : 0.0,
          ];
        }
        if (type.startsWith('Handle<')) {
          return {r'$handle': hex64(symbolOfLua(s)), 'file': s};
        }
        // AnimOrChore FromString (formats "AnimOrChore"): both
        // handles cleared, then the name's extension picks the slot — a
        // `.chore` sets mhChore, an `.anm` mhAnim; any other name (or "")
        // leaves the value empty, still a success. Chase.lua switches the
        // running idles this way.
        if (type == 'AnimOrChore') {
          final lower = s.toLowerCase();
          const none = {r'$handle': '0000000000000000'};
          Object slot(bool on) =>
              on ? {r'$handle': hex64(symbolOfLua(s)), 'file': s} : none;
          return {
            r'$type': 'AnimOrChore',
            'mhAnim': slot(lower.endsWith('.anm')),
            'mhChore': slot(lower.endsWith('.chore')),
          };
        }
        // A ScriptEnum takes any string as its value, listed or not
        // (formats/telltale/engine-api/frame.md, "Typed values") [ORACLE2
        // ep201 Beacon Town - Freewalk: ScriptEnum:BlendTypes].
        if (type.startsWith('ScriptEnum:')) {
          return {r'$type': type, 'mCurValue': luaText(s)};
        }
        // An enum by its value name (FromString).
        final from0 = enumNamesFrom0[type];
        if (from0 != null || enumNames.containsKey(type)) {
          final i = (from0 ?? enumNames[type]!).indexOf(s);
          return i < 0
              ? notTyped
              : {
                  r'$type': type,
                  'mVal': from0 != null ? i : i + 1,
                  'Baseclass_EnumBase': null,
                };
        }
        return notTyped;
      case final LuaUserdata u:
        final v = vectors.of(u);
        if (v != null) {
          return type == 'Vector3'
              ? [v[0].toDouble(), v[1].toDouble(), v[2].toDouble()]
              : notTyped;
        }
        if (u.payload is SymbolValue) {
          return type == 'Symbol'
              ? {r'$sym': hex64((u.payload as SymbolValue).crc)}
              : notTyped;
        }
        return notTyped;
      case final LuaTable t:
        final h = handleOf(t);
        if (h != null) {
          if (type.startsWith('Handle<')) {
            return {r'$handle': hex64(h.crc), 'file': ?h.file};
          }
          if (type == 'AnimOrChore') {
            final anim = h.ext == 'anm';
            Object handle(bool on) => on
                ? {r'$handle': hex64(h.crc), 'file': ?h.file}
                : {r'$handle': '0000000000000000'};
            return {
              r'$type': 'AnimOrChore',
              'mhAnim': handle(anim),
              'mhChore': handle(!anim),
            };
          }
          return notTyped;
        }
        double g(String k) => f32(_tonumber(t.get(k)));
        switch (type) {
          case 'Vector3':
            return [g('x'), g('y'), g('z')];
          case 'Vector2':
            return [g('x'), g('y')];
          case 'Color':
            return [g('r'), g('g'), g('b'), g('a')];
        }
        if (type.startsWith('TRange')) {
          return {r'$type': type, 'min': g('min'), 'max': g('max')};
        }
        return notTyped;
      default:
        return notTyped;
    }
  }
}

/// A container iterator's state (`c:iterator()`'s closure): the
/// next index, whether a List is past its end, a Map's current entry.
class ContainerIterator {
  ContainerIterator(this.objects, this.c);
  final LuaObjects objects;
  final ContainerRef c;
  int i = 0;
  bool atEnd = false;
  List? node;

  int step(LuaThread l2) {
    if (c.keyed) {
      final n = node;
      if (n == null) return 0;
      final idx = c.entries.indexWhere((e) => identical(e, n));
      node = idx >= 0 && idx + 1 < c.length ? c.entries[idx + 1] as List : null;
      l2.push(objects.pushTyped(c.keyType, n[0]));
      l2.push(objects.pushTyped(c.elementType, n[1]));
      return 2;
    }
    if (atEnd || i >= c.length) return 0;
    final e = c.at(i++);
    if (c.isList && i >= c.length) atEnd = true;
    l2.push(e == null ? null : objects.pushTyped(c.elementType, e));
    return 1;
  }
}

/// `lua_tonumber` of a table field: a number, a numeric string; else 0.
double _tonumber(Object? v) => switch (v) {
  final double d => d,
  final String s => stringToNumber(s) ?? 0,
  _ => 0,
};

final class _NotTyped {
  const _NotTyped();
}
