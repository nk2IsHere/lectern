// S2's boot bindings: the quality queries, the localization registry,
// resource-set reconfiguration and listing, traced in Minecraft2.exe
// (formats/s2/bindings.md "The boot"). Bound for S2 sessions only.
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/objects.dart';
import '../scenes/resource_sets.dart';
import '../session/session.dart';

/// One `Localization::Language` of `project_localization.prop`'s
/// "Loc: Languages" (the exe's language registry, loaded at start).
class S2Language {
  S2Language(this.crc, this.audioSet, this.subgroups);
  final int crc;
  final String audioSet;
  final Map<String, String> subgroups;
}

/// The registry in the map's order (by Symbol, as the exe's std::map).
List<S2Language> s2Languages(GameSession s) {
  final set = s.runtime.props.resource('project_localization.prop');
  final v = set?.get(symbolOfLua('Loc: Languages'))?.value;
  final out = <S2Language>[];
  if (v is! Map) return out;
  for (final e in (v[r'$map'] as List? ?? const []).cast<List>()) {
    final key = (e[0] as Map)[r'$sym'] as String;
    final lang = e[1] as Map;
    final groups = <String, String>{
      for (final g
          in ((lang['mSubgroupToResourceSetName'] as Map?)?[r'$map'] as List? ??
                  const [])
              .cast<List>())
        g[0] as String: g[1] as String,
    };
    out.add(
      S2Language(
        PropertyStore.parseKey(key),
        lang['mAudioResourceSetName'] as String? ?? '',
        groups,
      ),
    );
  }
  out.sort((a, b) => _unsigned(a.crc, b.crc));
  return out;
}

int _unsigned(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);

void bindSeason2Boot(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;
  final sets = s.resourceSets;
  List<S2Language>? registry;
  List<S2Language> langs() => registry ??= s2Languages(s);
  S2Language? lang(Object? v) {
    final crc = ctx.objects.symbols.luaToSymbol(v);
    for (final l in langs()) {
      if (l.crc == crc) return l;
    }
    return null;
  }

  // The adapter's quality tier (2, 3 or 4 by a GPU score) and its memory
  // tier: the oracle's card answers 4 and 4, which every player gets (a
  // ruling, as PlatformGetGPUMemory's fixed card) [ORACLE2 boot values].
  for (final n in ['PlatformGetGPUQuality', 'PlatformGetGPUMemoryQuality']) {
    b(n, (L) {
      L.setTop(0);
      L.push(4.0);
      return 1;
    });
  }
  // Sets the preloader's low-quality flag, which only the exe's preload
  // packages read.
  b('ResourceEnableLowQualityPreload', (L) {
    L.setTop(0);
    return 0;
  });

  // The registry's languages whose resource set exists, in the registry's
  // order, as Symbols.
  b('LocalizationGetAllInstalledLanguages', (L) {
    L.setTop(0);
    final t = LuaTable();
    var i = 1;
    for (final l in langs()) {
      if (sets.bySymbol(l.crc) == null) continue;
      t.setInt(i++, ctx.objects.symbols.push(l.crc));
    }
    L.push(t);
    return 1;
  });
  // The language's audio set name ("" when it has none); nil for a language
  // the registry lacks.
  b('LocalizationGetAudioResourceSetName', (L) {
    final l = lang(L.arg(1));
    L.setTop(0);
    L.push(l?.audioSet);
    return 1;
  });
  // The language's set for a subgroup (the group's text: 201 → "201");
  // "" for a group it lacks, nil for a language the registry lacks.
  b('LocalizationGetSubgroupResourceSetName', (L) {
    final l = lang(L.arg(1));
    final g = L.toStr(2) ?? '';
    L.setTop(0);
    L.push(l == null ? null : l.subgroups[g] ?? '');
    return 1;
  });

  // ResourceSetReconfigure({set = true|false|priority, ...}): every existing
  // set asked on that is off, with a number for its priority, and every
  // one asked off that is on, applied together.
  b('ResourceSetReconfigure', (L) {
    final t = L.arg(1);
    L.setTop(0);
    if (t is! LuaTable) return 0;
    final on = <(ResourceSet, Object?)>[], off = <ResourceSet>[];
    Object? k;
    while (true) {
      final next = t.next(k);
      if (next == null) break;
      k = next.$1;
      final set = sets.bySymbol(ctx.objects.symbols.luaToSymbol(k));
      if (set == null) continue;
      final v = next.$2;
      if (v != null && v != false) {
        if (!set.enabled && !on.any((x) => identical(x.$1, set))) {
          on.add((set, v));
        }
      } else if (set.enabled && !off.contains(set)) {
        off.add(set);
      }
    }
    for (final set in off) {
      set.enabled = false;
    }
    for (final (set, v) in on) {
      if (v is double) set.priority = v.truncate();
      set.enabled = true;
    }
    return 0;
  });

  // ResourceSetGetAll(name, dynamic, bootable, sticky): every set with the
  // asked flags, in Symbol order; with a name, none.
  b('ResourceSetGetAll', (L) {
    final n = L.getTop();
    final name = n >= 1 ? L.toStr(1) ?? '' : '';
    bool flag(int i) => n >= i && L.arg(i) != null && L.arg(i) != false;
    final dyn = flag(2), boot = flag(3), sticky = flag(4) || flag(5);
    L.setTop(0);
    final t = LuaTable();
    if (name.isEmpty) {
      final list = [
        for (final set in sets.all)
          if ((!dyn || set.dynamic) &&
              (!boot || set.bootable) &&
              (!sticky || set.sticky))
            symbolOfLua(set.name),
      ]..sort(_unsigned);
      for (var i = 0; i < list.length; i++) {
        t.setInt(i + 1, ctx.objects.symbols.push(list[i]));
      }
    }
    L.push(t);
    return 1;
  });
}
