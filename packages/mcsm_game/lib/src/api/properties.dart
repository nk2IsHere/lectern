// Property bindings (REPORT-engine Q4; REPORT-api-engine §E containers).
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/containers.dart';
import '../session.dart';

/// A type name as `PropertyCreate` takes it (looked up by Symbol, so
/// case-insensitive; "int" is int32), or null when unknown.
String? canonicalPropType(String name) {
  final lower = name.toLowerCase();
  const simple = {
    'bool': 'bool',
    'int': 'int32',
    'int32': 'int32',
    'uint32': 'uint32',
    'float': 'float',
    'double': 'double',
    'string': 'String',
    'symbol': 'Symbol',
    'vector2': 'Vector2',
    'vector3': 'Vector3',
    'color': 'Color',
    'quaternion': 'Quaternion',
    'propertyset': 'PropertySet',
    'animorchore': 'AnimOrChore',
    'locationinfo': 'LocationInfo',
  };
  final s = simple[lower];
  if (s != null) return s;
  for (final p in const [
    'Map<',
    'List<',
    'DCArray<',
    'Set<',
    'Handle<',
    'TRange<',
  ]) {
    if (lower.startsWith(p.toLowerCase())) return p + name.substring(p.length);
  }
  if (lower.startsWith('scriptenum:')) {
    return 'ScriptEnum:${name.substring(11)}';
  }
  return null;
}

/// The default value of a new key of [type].
Object? defaultPropValue(String type) {
  const zero = {r'$handle': '0000000000000000'};
  return switch (type) {
    'bool' => false,
    'int32' || 'uint32' => 0,
    'float' || 'double' => 0.0,
    'String' => '',
    'Symbol' => {r'$sym': '0000000000000000'},
    'Vector2' => [0.0, 0.0],
    'Vector3' => [0.0, 0.0, 0.0],
    'Color' => [0.0, 0.0, 0.0, 0.0],
    'Quaternion' => [0.0, 0.0, 0.0, 1.0],
    'PropertySet' => <String, Object?>{
      r'$type': 'PropertySet',
      'version': 2,
      'flags': 0,
      'parents': <Object?>[],
      'props': <Object?>[],
    },
    'AnimOrChore' => {r'$type': 'AnimOrChore', 'mhAnim': zero, 'mhChore': zero},
    _ when type.startsWith('Map<') => {r'$map': <Object?>[]},
    _ when isContainerType(type) => <Object?>[],
    _ when type.startsWith('Handle<') => zero,
    _ when type.startsWith('TRange<') => {
      r'$type': type,
      'min': 0.0,
      'max': 0.0,
    },
    _ when type.startsWith('ScriptEnum:') => {r'$type': type, 'mCurValue': ''},
    _ => null,
  };
}

/// `PropertyGet/Set/Exists/Create/Remove`, `PropertyAddGlobal`,
/// `PropertyHasGlobal`, `PropertyGetGlobals`, the key callbacks, the
/// containers.
void bindPropertyApi(LuaContext ctx) {
  final b = ctx.api.bind;
  int key(LuaThread L, int i) => ctx.objects.symbols.luaToSymbol(L.arg(i));

  b('PropertyGet', (L) {
    final v = ctx.toPropSet(L.arg(1))?.get(key(L, 2));
    L.push(v == null ? null : ctx.objects.pushTyped(v.type, v.value));
    return 1;
  });
  b('PropertySet', (L) {
    final set = ctx.toPropSet(L.arg(1));
    if (set != null) ctx.writeProp(set, key(L, 2), L.arg(3));
    return 0;
  });
  b('PropertyExists', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final k = key(L, 2);
    final parents = L.getTop() < 3 || (L.arg(3) != null && L.arg(3) != false);
    L.push(set != null && (parents ? set.has(k) : set.own(k) != null));
    return 1;
  });
  b('PropertyCreate', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final k = key(L, 2);
    final type = canonicalPropType(L.toStr(3) ?? '');
    final hasValue = L.getTop() >= 4;
    final value = L.arg(4);
    if (set == null || type == null || set.own(k) != null) return 0;
    set.create(k, type, defaultPropValue(type));
    if (hasValue) ctx.writeProp(set, k, value);
    return 0;
  });
  b('PropertyRemove', (L) {
    ctx.toPropSet(L.arg(1))?.remove(key(L, 2));
    return 0;
  });
  b('PropertyAddGlobal', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final parent = ctx.toPropSet(L.arg(2));
    if (set != null && parent != null) set.addParent(parent);
    return 0;
  });
  b('PropertyHasGlobal', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final parent = ctx.toPropSet(L.arg(2));
    // 0x748ac0 → IsMyParent: direct parents unless arg 3 is true.
    final recursive = L.arg(3) != null && L.arg(3) != false;
    L.push(
      set != null &&
          parent != null &&
          !identical(set, parent) &&
          (recursive ? set.isOrInherits(parent) : set.parents.contains(parent)),
    );
    return 1;
  });
  b('PropertyGetGlobals', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final t = LuaTable();
    var i = 1;
    for (final p in set?.parents ?? const <PropSet>[]) {
      t.setInt(i++, ctx.propSetTable(p));
    }
    L.push(t);
    return 1;
  });

  /// `fn` as a string or number names a global, resolved now (a non-function
  /// is never called); anything else is taken as is.
  Object? callbackOf(LuaThread L, int i) {
    final v = L.arg(i);
    if (v is String || v is double) {
      final f = ctx.vm.globals.get(L.toStr(i)!);
      return f is LuaFunction ? f : null;
    }
    return v;
  }

  b('PropertyAddKeyCallback', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final fn = callbackOf(L, 3);
    if (set != null && fn != null) set.addKeyCallback(key(L, 2), fn);
    return 0;
  });
  b('PropertyRemoveKeyCallback', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final fn = callbackOf(L, 3);
    if (set != null && fn != null) set.removeKeyCallback(key(L, 2), fn);
    return 0;
  });
  b('PropertyHasKeyCallback', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final fn = callbackOf(L, 3);
    L.push(set != null && fn != null && set.hasKeyCallback(key(L, 2), fn));
    return 1;
  });

  // --- Containers (0x6f8860, 0x6f8980, 0x6f9390, 0x6f97d0) -------------

  ContainerRef? container(Object? v) {
    final o = ctx.objects.cache.objectOf(v);
    return o is ContainerRef ? o : null;
  }

  b('ContainerGetNumElements', (L) {
    L.push((container(L.arg(1))?.length ?? 0).toDouble());
    return 1;
  });
  b('ContainerGetElement', (L) {
    final c = container(L.arg(1));
    final k = L.arg(2);
    Object? e;
    if (c != null) {
      e = c.keyed && k is String
          ? c.byKey(k)
          : c.at((L.toNumber(2) ?? -1).truncate());
    }
    L.push(e == null ? null : ctx.objects.pushTyped(c!.elementType, e));
    return 1;
  });
  b('ContainerInsertElement', (L) {
    final c = container(L.arg(1));
    if (c == null) return 0;
    final (ok, v) = ctx.objects.toTyped(c.elementType, L.arg(2));
    if (!ok) return 0;
    if (c.keyed) {
      if (L.getTop() != 3) return 0;
      final (kok, k) = ctx.objects.toTyped(c.keyType, L.arg(3));
      if (kok) c.insert(v, key: k);
    } else {
      c.insert(v);
    }
    return 0;
  });
  b('ContainerSetElement', (L) {
    final c = container(L.arg(1));
    if (c == null) return 0;
    final (ok, v) = ctx.objects.toTyped(c.elementType, L.arg(3));
    if (!ok) return 0;
    final k = L.arg(2);
    if (c.keyed && k is String) {
      c.set(v, key: k);
    } else {
      c.set(v, index: (L.toNumber(2) ?? -1).truncate());
    }
    return 0;
  });
}
