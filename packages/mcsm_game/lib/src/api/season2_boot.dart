// S2's boot bindings: the quality queries, resource-set reconfiguration and
// listing, traced in Minecraft2.exe (formats/s2/bindings.md "The boot"); the
// localization registry's are season2_localization.dart's. Bound for S2
// sessions only.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/resource_sets.dart';
import '../session/session.dart';

int _unsigned(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);

void bindSeason2Boot(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;
  final sets = s.resourceSets;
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
