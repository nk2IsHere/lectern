// The boot path's engine calls: resource sets, prefs, save bundles, the PC
// retail platform, the resource cache, ResetGame.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../scenes/resource_sets.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';
import 'versions.dart';

/// A `*`/`?` file mask as a case-insensitive pattern.
RegExp fileMask(String mask) => RegExp(
  '^${mask.split('').map((c) => switch (c) {
    '*' => '.*',
    '?' => '.',
    _ => RegExp.escape(c),
  }).join()}\$',
  caseSensitive: false,
);

// alloc-setup: binds once; its closures are what the scripts call.
void bindBootApi(LuaContext ctx) {
  final s = ctx.session;
  final sets = s.resourceSets;
  final b = ctx.api.bind;

  void constant(String name, Object? value) => b(name, (L) {
    L.setTop(0);
    L.push(value);
    return 1;
  });

  // --- Platform -----------------------------------------------------------
  constant('IsEnginePC', true);
  for (final n in [
    'IsEngineMac',
    'IsEngineIPhone',
    'IsEngineAndroid',
    'IsEngineAndroidTV',
    'IsEnginePS3',
    'IsEnginePS4',
    'IsEngineVita',
    'IsEngineWii',
    'IsEngineWiiU',
    'IsEngineXbox360',
    'IsEngineXBOne',
    'IsToolBuildRaw',
    'InputSupportsTouch',
    'InputHasTouch',
  ]) {
    constant(n, false);
  }
  constant('PlatformIsUserSignedIn', true);
  // Offline, both exes answer true, as PlatformIsUserSignedIn (see
  // formats/telltale/engine-api/frame.md, "PC retail answers") [ORACLE2 boot
  // menu] [ORACLE ep101 adv_forestTreehouse].
  b('IsUserSignedIn', (L) {
    L.setTop(0);
    L.push(true);
    return 1;
  });
  // The GOG install ships Galaxy.dll, so IsRunningGog and IsRunningSteam are
  // both true: DLCStatus_Refresh takes its Steam branch, IsPlatformTTG is
  // false and Menu_Main adds no store button (see formats/telltale/
  // engine-api/frame.md, "PC retail answers") [ORACLE VM 1].
  constant('IsRunningGog', true);
  constant('IsRunningSteam', true);
  // True on PC: the main menu's Save Files button (Menu_Main.lua; see
  // formats/telltale/engine-api/frame.md, "PC retail answers").
  constant('PlatformIsUserSpaceAvailable', true);
  // Always false on PC (PlatformIsDiscBootGame feeds
  // MenuUtils_PlatformIsDiscBuild and Episode Select; see formats/telltale/
  // engine-api/frame.md, "PC retail answers").
  for (final n in [
    'PlatformIsDiscBootGame',
    'PlatformIsAgeRestricted',
    'PlatformIsSystemUpdateRequired',
    'PlatformIsTitleUpdateRequired',
  ]) {
    constant(n, false);
  }
  constant('FileGetHomeDirectory', '');
  // A string from Platform_PC slot 0 (exact text [INF]).
  constant('PlatformGetDeviceModel', 'PC');
  b('LangSetCurLanguage', (L) {
    s.language = (L.toStr(1) ?? '').toLowerCase();
    L.setTop(0);
    return 0;
  });
  b('LangGetCurLanguage', (L) {
    L.setTop(0);
    L.push(s.language);
    return 1;
  });
  b('StringToSymbol', (L) {
    final v = L.toStr(1) ?? '';
    L.setTop(0);
    L.push(ctx.objects.symbols.push(symbolOfLua(v)));
    return 1;
  });
  // RenderAfterEffectsOnOff and RenderSetFXShadowsRenderingQuality read their
  // argument and do nothing in the PC exe, though Project.lua calls both by
  // Render Quality (see formats/telltale/visual/post.md, "Where S1 keeps it").
  for (final n in [
    'ScriptEnumSetValues',
    'RenderAfterEffectsOnOff',
    'RenderSetFXShadowsRenderingQuality',
    'Revert',
    'ResourceArchiveSetCacheMode',
    'ResourceSetDefaultLocation',
  ]) {
    b(n, (L) {
      L.setTop(0);
      return 0;
    });
  }

  // CursorSet(name): cursor 0 draws from the prop `<name>.prop`
  // (Cursor_Highlight swaps cursor_default / cursor_highlight on button
  // hover). An unknown prop leaves it as is.
  b('CursorSet', (L) {
    final name = L.toStr(1);
    L.setTop(0);
    if (name == null || name.isEmpty) return 0;
    final file = name.toLowerCase().endsWith('.prop') ? name : '$name.prop';
    if (s.runtime.props.resource(file) case final p?) {
      s.controls.cursorProps = p;
    }
    return 0;
  });

  // --- The resource cache: no logic effect -------------------------------
  b('ResourceAchiveFind', (L) {
    L.setTop(0);
    L.push(LuaTable());
    return 1;
  });
  constant('ResourceArchiveIsActive', true);
  b('ResourceLocationGetNames', (L) {
    final loc = (L.toStr(1) ?? '').toLowerCase();
    final mask = fileMask(L.toStr(2) ?? '*');
    L.setTop(0);
    final names = <String>{
      for (final set in sets.all)
        if (set.location.toLowerCase() == loc)
          for (final f in set.fileNames)
            if (mask.hasMatch(f)) f,
      // The user store's files (bundles, logs) at their location.
      for (final f in s.storeNames(loc))
        if (mask.hasMatch(f)) f,
    }.toList()..sort();
    final t = LuaTable();
    for (var i = 0; i < names.length; i++) {
      t.setInt(i + 1, names[i]);
    }
    L.push(t);
    return 1;
  });

  // --- Resource sets ---------------------------------------------------------
  int sym(LuaThread L, int i) => ctx.objects.symbols.luaToSymbol(L.arg(i));
  b('ResourceSetExists', (L) {
    L.push(sets.bySymbol(sym(L, 1)) != null);
    return 1;
  });
  // An unknown set only writes its name to the console and returns false:
  // no script error (see formats/telltale/engine-api/frame.md, "Resource
  // sets").
  b('ResourceSetEnabled', (L) {
    final set = sets.bySymbol(sym(L, 1));
    L.setTop(0);
    L.push(set?.enabled ?? false);
    return 1;
  });
  for (final (name, flag) in [
    ('ResourceSetIsSticky', (ResourceSetFlags f) => f.sticky),
    ('ResourceSetIsBootable', (ResourceSetFlags f) => f.bootable),
    ('ResourceSetIsDynamic', (ResourceSetFlags f) => f.dynamic),
  ]) {
    b(name, (L) {
      final set = sets.bySymbol(sym(L, 1));
      L.setTop(0);
      if (set == null) return 0;
      L.push(flag(ResourceSetFlags(set.sticky, set.bootable, set.dynamic)));
      return 1;
    });
  }
  b('ResourceSetEnable', (L) {
    final set = sets.bySymbol(sym(L, 1));
    if (set != null && !set.enabled) {
      if (L.getTop() > 1) set.priority = (L.toNumber(2) ?? 0).truncate();
      set.enabled = true;
    }
    L.setTop(0);
    return 0;
  });
  b('ResourceSetDisable', (L) {
    final set = sets.bySymbol(sym(L, 1));
    L.setTop(0);
    if (set == null) {
      L.push(null);
      return 1;
    }
    set.enabled = false;
    L.push(true);
    return 1;
  });
  b('ResourceSetResourceExists', (L) {
    final set = sets.bySymbol(sym(L, 1));
    final file = (L.toStr(2) ?? '').toLowerCase();
    L.setTop(0);
    L.push(set == null || set.files.contains(file));
    return 1;
  });

  // --- Prefs, save bundles ---------------------------------------------------
  b('GetPreferences', (L) {
    L.setTop(0);
    L.push(ctx.propSetTable(s.prefs));
    return 1;
  });
  b('BundleGetResource', (L) {
    final bundle = ctx.objects.handleOf(L.arg(1))?.file ?? L.toStr(1) ?? '';
    final key = sym(L, 2);
    L.setTop(0);
    final entries = s.resources.bundles[bundle.toLowerCase()];
    final set = entries?.entries
        .where((e) => symbolOfName(e.key) == key)
        .firstOrNull
        ?.value;
    L.push(set == null ? null : ctx.propSetTable(set));
    return 1;
  });
  // PropertyGetKeys: ascending CRC order, the parents' keys included [INF]
  // (see formats/telltale/engine-api/properties.md, "Property sets").
  b('PropertyGetKeys', (L) {
    final set = ctx.toPropSet(L.arg(1));
    L.setTop(0);
    final t = LuaTable();
    var i = 1;
    for (final k in set?.keys() ?? const <int>[]) {
      t.setInt(i++, ctx.objects.symbols.push(k));
    }
    L.push(t);
    return 1;
  });

  // RenderSetAspectRatio(number): the screen's aspect (float32); a change
  // resets the device, whose screen then follows it. Episodes set 16:9, the
  // menus the window's (see formats/telltale/visual/post.md, "Render area").
  // S2 letterboxes to it with no force call: its episodes call only this
  // (EpisodeSystem.lua), and the exe draws 1280x720 in a 1280x800 window.
  // [ORACLE2 A2 capture] [INF the rule]
  b('RenderSetAspectRatio', (L) {
    final v = L.toNumber(1) ?? 0;
    L.setTop(0);
    s.display.renderAspect = f32(v.toDouble());
    if (s.runtime.engine.rules.aspectSetForces) s.display.forceAspect = true;
    return 0;
  });
  // RenderForce_16_by_9_AspectRatio(bool): the argument is read and ignored:
  // the force flag goes on and the aspect to 16:9 (see formats/telltale/
  // visual/post.md, "Render area").
  b('RenderForce_16_by_9_AspectRatio', (L) {
    L.setTop(0);
    s
      ..display.forceAspect = true
      ..display.renderAspect = f32(16 / 9);
    return 0;
  });

  // --- ResetGame: a request processed later in the frame (see
  // formats/telltale/engine-api/frame.md, "Boot and resets").
  b('ResetGame', (L) {
    final script = L.arg(1) is String ? L.arg(1) as String : '';
    final names = <int>[];
    final list = L.arg(2);
    if (list is LuaTable) {
      Object? k;
      while (true) {
        final next = list.next(k);
        if (next == null) break;
        k = next.$1;
        names.add(ctx.objects.symbols.luaToSymbol(next.$2));
      }
    }
    L.setTop(0);
    s.requestResetGame(script, names);
    return 0;
  });

  // Traced in Minecraft2.exe only (formats/s2/bindings.md "The boot"): the
  // quality queries and the resource-set reconfiguration; on another exe the
  // names keep their stubs. The resource checks and the set listing below
  // bind for both exes.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // The adapter's quality tier (2, 3 or 4 by a GPU score) and its memory
  // tier: the oracle's card answers 4 and 4, which every player gets (a
  // ruling, as PlatformGetGPUMemory's fixed card) [ORACLE2 boot values].
  for (final n in ['PlatformGetGPUQuality', 'PlatformGetGPUMemoryQuality']) {
    mc2(n, (L) {
      L.setTop(0);
      L.push(4.0);
      return 1;
    });
  }
  // The About page's versions (Menu_About.lua); without them its gsub
  // throws and the page never opens.
  mc2('EngineGetVersion', (L) {
    L.setTop(0);
    L.push(engineVersionText);
    return 1;
  });
  mc2('PlatformGetBuildVersion', (L) {
    L.setTop(0);
    L.push(playerBuildVersion);
    return 1;
  });
  // Sets the preloader's low-quality flag, which only the exe's preload
  // packages read.
  mc2('ResourceEnableLowQualityPreload', (L) {
    L.setTop(0);
    return 0;
  });

  // Whether the resource system can load the named file: a file of the
  // slice (the episode select picks each episode's pictures for the
  // player's Jesse by it). A path (the home directory's files) answers
  // false, as the store keeps none of them (formats/s2/bindings.md "The
  // boot"). GameApp.exe answers the same [ORACLE ep101 adv_forestTreehouse].
  b('FileExists', (L) {
    final n = L.toStr(1);
    L.setTop(0);
    L.push(
      n != null &&
          !n.contains('/') &&
          !n.contains(r'\') &&
          !n.contains(':') &&
          s.resourceName(n) != null,
    );
    return 1;
  });

  // ResourceSetReconfigure({set = true|false|priority, ...}): every existing
  // set asked on that is off, with a number for its priority, and every
  // one asked off that is on, applied together.
  mc2('ResourceSetReconfigure', (L) {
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
  // asked flags, in Symbol order; with a name, none. GameApp.exe answers
  // the same [ORACLE ep101 adv_forestTreehouse].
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

/// A set's flags, for the IsSticky/IsBootable/IsDynamic getters.
class ResourceSetFlags {
  const ResourceSetFlags(this.sticky, this.bootable, this.dynamic);
  final bool sticky, bootable, dynamic;
}

int _unsigned(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);
