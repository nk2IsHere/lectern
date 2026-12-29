// Property and container bindings.
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/containers.dart';
import '../lua/objects.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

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

/// `PropertyGet/Set/Exists/Create/Remove`, `PropertyAddGlobal`,
/// `PropertyHasGlobal`, `PropertyGetGlobals`, the key callbacks, the
/// containers.
// alloc-setup: binds once; its closures are what the scripts call.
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
    // Recursive unless a third argument is given and false (nil counts as
    // false); true for the set itself (see formats/telltale/engine-api/
    // properties.md, "Property sets").
    final recursive =
        L.getTop() <= 2 || (L.arg(3) != null && L.arg(3) != false);
    L.push(
      set != null &&
          parent != null &&
          (identical(set, parent) ||
              (recursive
                  ? set.isOrInherits(parent)
                  : set.parents.contains(parent))),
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
  // PropertyHasKeyCallback(set, key [, fn]): with two arguments, whether the
  // key has any callback (see formats/telltale/engine-api/properties.md,
  // "Key callbacks and flushes").
  b('PropertyHasKeyCallback', (L) {
    final set = ctx.toPropSet(L.arg(1));
    if (L.getTop() <= 2) {
      final k = key(L, 2);
      L.setTop(0);
      L.push(set != null && set.hasKeyCallback(k));
      return 1;
    }
    final fn = callbackOf(L, 3);
    L.push(set != null && fn != null && set.hasKeyCallback(key(L, 2), fn));
    return 1;
  });

  // --- Local keys, globals and removal ---------------------------------

  b('PropertyIsLocal', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final k = key(L, 2);
    L.setTop(0);
    L.push(set != null && identical(set.ownerOf(k), set));
    return 1;
  });
  b('PropertyMakeLocal', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final k = key(L, 2);
    L.setTop(0);
    final owner = set?.ownerOf(k);
    if (set == null || owner == null || identical(owner, set)) {
      L.push(false);
      return 1;
    }
    // MakeKeyLocal in the write target: nothing if it holds the
    // key already; else a copy, or for an embedded set an inheriting one.
    final target = set.endTarget;
    final cur = set.get(k)!;
    if (!identical(target.ownerOf(k), target)) {
      if (cur.type == 'PropertySet' && cur.value is Map) {
        final copy = defaultPropValue('PropertySet') as Map;
        target.forceLocal(k, 'PropertySet', copy);
        ctx.embeddedSet(copy).addParent(ctx.embeddedSet(cur.value as Map));
      } else {
        target.forceLocal(k, cur.type, copyPropValue(cur.value));
      }
    }
    L.push(true);
    return 1;
  });
  b('PropertyClearKeys', (L) {
    final set = ctx.toPropSet(L.arg(1));
    L.setTop(0);
    if (set != null) {
      set.clearRecords();
      set.endTarget.clearLocal();
    }
    return 0;
  });
  for (final (name, parents) in [
    ('PropertyImportKeyValues', true),
    ('PropertyImportLocalKeyValues', false),
  ]) {
    b(name, (L) {
      final dst = ctx.toPropSet(L.arg(1));
      final src = ctx.toPropSet(L.arg(2));
      final filter = L.getTop() >= 3 ? ctx.toPropSet(L.arg(3)) : null;
      L.setTop(0);
      if (dst != null && src != null) {
        importKeys(dst, src, parents: parents, filter: filter);
      }
      return 0;
    });
  }
  for (final (name, add) in [
    ('PropertyAddMultiKeyCallback', true),
    ('PropertyRemoveMultiKeyCallback', false),
  ]) {
    b(name, (L) {
      final set = ctx.toPropSet(L.arg(1));
      final source = L.arg(2) == null ? null : ctx.toPropSet(L.arg(2));
      final fn = callbackOf(L, 3);
      final parents =
          L.getTop() <= 3 || (L.arg(4) != null && L.arg(4) != false);
      L.setTop(0);
      if (set == null || fn == null) return 0;
      for (final k in (source ?? set).keys(parents: parents)) {
        if (!add) {
          set.removeKeyCallback(k, fn);
        } else if (!set.addKeyCallback(k, fn)) {
          ctx.session.log(
            'ScriptError: PropertyAddMultiKeyCallback: duplicate',
          );
        }
      }
      return 0;
    });
  }
  b('PropertyGetKeyType', (L) {
    final v = ctx.toPropSet(L.arg(1))?.get(key(L, 2));
    L.setTop(0);
    L.push(v == null ? null : ctx.objects.symbols.push(symbolOfLua(v.type)));
    return 1;
  });
  b('PropertyGetValuePropertySet', (L) {
    final owner = ctx.toPropSet(L.arg(1))?.ownerOf(key(L, 2));
    L.setTop(0);
    L.push(owner == null ? null : ctx.propSetTable(owner));
    return 1;
  });

  // --- Containers (see formats/telltale/engine-api/frame.md, "Containers") -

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
          ? c.byKey(c.keyType == 'String' ? luaText(k) : k)
          : c.at((L.toNumber(2) ?? -1).truncate());
    }
    L.push(e == null ? null : ctx.objects.pushTyped(c!.elementType, e));
    return 1;
  });
  b('ContainerInsertElement', (L) {
    final c = container(L.arg(1));
    if (c == null) return 0;
    // No value is the element type's default, as `c:insert` makes it:
    // Build.lua's SaveData inserts a PropertySet element this way and
    // fills the one it gets back [ORACLE2 ep201 Beacon Town - Freewalk,
    // research slot_restore.txt: 35 elements].
    Object? v;
    if (L.arg(2) == null) {
      v = defaultPropValue(c.elementType);
    } else {
      final (ok, t) = ctx.objects.toTyped(c.elementType, L.arg(2));
      if (!ok) return 0;
      v = t;
    }
    if (c.keyed) {
      if (L.getTop() != 3) return 0;
      final (kok, k) = ctx.objects.toTyped(c.keyType, L.arg(3));
      if (kok) c.insert(v, key: k);
    } else {
      c.insert(v);
    }
    return 0;
  });
  b('ContainerClear', (L) {
    final c = container(L.arg(1));
    if (c != null) {
      c.entries.clear();
      c.mutated();
    }
    L.setTop(0);
    return 0;
  });
  // An array's name is "%d" of the index (no bounds check); a
  // Map's is the i-th key (i ≤ 0 → the first; out of range → "").
  b('ContainerGetElementName', (L) {
    final c = container(L.arg(1));
    final i = (L.toNumber(2) ?? 0).truncate();
    L.setTop(0);
    if (c == null) {
      L.push('');
    } else if (!c.keyed) {
      L.push('$i');
    } else {
      final at = i <= 0 ? 0 : i;
      final k = at < c.length ? c.keyAt(at) : null;
      L.push(k == null ? '' : (k is String ? k : '$k'));
    }
    return 1;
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

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // AgentImportAgentPropertyKeyValues(to, from, prop): every key of the
  // property set [prop] (its parents' too) takes from's value on to.
  mc2('AgentImportAgentPropertyKeyValues', (L) {
    final to = ctx.toAgent(L.arg(1)), from = ctx.toAgent(L.arg(2));
    final keys = ctx.toPropSet(L.arg(3))?.keys() ?? const <int>[];
    L.setTop(0);
    if (to == null || from == null) return 0;
    final s = ctx.session;
    final src = s.agentProps(from.name), dst = s.agentProps(to.name);
    for (final k in keys) {
      final v = src.get(k);
      if (v != null) dst.set(k, v.value);
    }
    return 0;
  });
}

/// A copy of a property's value, of which nothing is shared with [v].
Object? copyPropValue(Object? v) => switch (v) {
  final Map m => {for (final e in m.entries) e.key: copyPropValue(e.value)},
  final List l => [for (final x in l) copyPropValue(x)],
  _ => v,
};

/// `PropSet_Import` (see formats/telltale/engine-api/properties.md,
/// "Property sets"): [src]'s own keys created or overwritten in
/// [dst] (with a [filter], only keys it has); with [parents], each parent's
/// keys added where [dst] lacks them, then the parent itself (only the
/// [filter] when given).
void importKeys(
  PropSet dst,
  PropSet src, {
  required bool parents,
  PropSet? filter,
  bool overwrite = true,
}) {
  if (src.flags & 0x10000 == 0) {
    for (final k in [...src.ownKeys]) {
      final v = src.own(k)!;
      if (v.value == null) continue;
      if (filter != null && !filter.has(k)) continue;
      if (!overwrite && dst.has(k)) continue;
      dst.setLocal(k, v.type, copyPropValue(v.value));
    }
  }
  if (!parents) return;
  for (final p in [...src.parents]) {
    importKeys(dst, p, parents: true, filter: filter, overwrite: false);
    if (!dst.parents.contains(p) && (filter == null || identical(p, filter))) {
      dst.addParent(p);
    }
  }
}
