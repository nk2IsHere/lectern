// The boot path's engine calls (REPORT-boot): resource sets, prefs, save
// bundles, the PC retail platform, the resource cache, ResetGame.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../session/session.dart';

/// A `*`/`?` file mask as a case-insensitive pattern.
RegExp fileMask(String mask) => RegExp(
  '^${mask.split('').map((c) => switch (c) {
    '*' => '.*',
    '?' => '.',
    _ => RegExp.escape(c),
  }).join()}\$',
  caseSensitive: false,
);

void bindBootApi(LuaContext ctx) {
  final s = ctx.session;
  final sets = s.resourceSets;
  final b = ctx.api.bind;

  void constant(String name, Object? value) => b(name, (L) {
    L.setTop(0);
    L.push(value);
    return 1;
  });

  // --- Platform (Q5) ------------------------------------------------------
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
    'FileExists',
  ]) {
    constant(n, false);
  }
  constant('PlatformIsUserSignedIn', true);
  // IsRunningGog → the Galaxy flag [0xe10a71] (0x74e600); IsRunningSteam →
  // that flag or the Steam one [0xe06a30] (0x74e5c0). The flag is set when
  // LoadLibrary("Galaxy.dll") succeeds (0x834e3c), and the GOG install the
  // port slices ships Galaxy.dll: both are true [ORACLE 2026-10-27, VM 1].
  // With them DLCStatus_Refresh takes its Steam branch (Episode 6–8
  // available, not purchased), IsPlatformTTG is false (the main menu's TTG
  // Account button) and Menu_Main adds no store ("Episodes") button.
  constant('IsRunningGog', true);
  constant('IsRunningSteam', true);
  // settop(0), then Platform_PC vfunc +0x18, 0x894280 `mov al, 1`
  // [0x719690]: the main menu's Save Files button (Menu_Main.lua).
  constant('PlatformIsUserSpaceAvailable', true);
  // settop(0), then Platform_PC vfunc +0x4c (age restricted) or +0xc (system
  // and title update required), both 0xa05c40 `xor al, al` [0x719710,
  // 0x719880, 0x719840].
  // PlatformIsDiscBootGame: Platform_PC +0x148, also 0xa05c40 [0x719ec0]
  // (MenuUtils_PlatformIsDiscBuild, Episode Select).
  for (final n in [
    'PlatformIsDiscBootGame',
    'PlatformIsAgeRestricted',
    'PlatformIsSystemUpdateRequired',
    'PlatformIsTitleUpdateRequired',
  ]) {
    constant(n, false);
  }
  constant('FileGetHomeDirectory', '');
  // A string from Platform_PC slot 0 (exact text INFERRED).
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
  // RenderAfterEffectsOnOff (0x72d4a0) and RenderSetFXShadowsRenderingQuality
  // (0x72d470) read their argument and do nothing in the PC exe, though
  // Project.lua calls both by Render Quality.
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
  // (REPORT-ui-traces (d); Cursor_Highlight swaps cursor_default /
  // cursor_highlight on button hover). An unknown prop leaves it as is.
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

  // --- The resource cache (Q3): no logic effect --------------------------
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

  // --- Resource sets (Q2) ----------------------------------------------------
  int sym(LuaThread L, int i) => ctx.objects.symbols.luaToSymbol(L.arg(i));
  b('ResourceSetExists', (L) {
    L.push(sets.bySymbol(sym(L, 1)) != null);
    return 1;
  });
  // An unknown set only writes its name to the console with no channel
  // [0x74161a] and returns false: no script error.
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
        .where((e) => symbolOfLua(e.key) == key)
        .firstOrNull
        ?.value;
    L.push(set == null ? null : ctx.propSetTable(set));
    return 1;
  });
  // PropertyGetKeys (PropSet_GetKeys 0x429a30): ascending CRC order, the
  // parents' keys included (INFERRED, REPORT-engine Q3).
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

  // RenderSetAspectRatio(number) (0x72d3f0 → 0x489a90): the screen's aspect
  // ([0xdd90b8], float32); a change resets the device, whose screen then
  // follows it (0x489720). Episodes set 16:9, the menus the window's.
  b('RenderSetAspectRatio', (L) {
    final v = L.toNumber(1) ?? 0;
    L.setTop(0);
    s.display.renderAspect = f32(v.toDouble());
    return 0;
  });
  // RenderForce_16_by_9_AspectRatio(bool) (0x72d280): the argument is read
  // and ignored: the force flag goes on ([0xdd3d8c] = 1, 0x489ac0) and the
  // aspect to 16:9 ([0xc33bb0]).
  b('RenderForce_16_by_9_AspectRatio', (L) {
    L.setTop(0);
    s
      ..display.forceAspect = true
      ..display.renderAspect = f32(16 / 9);
    return 0;
  });

  // --- ResetGame (0x718290 → 0x55ba10) ------------------------------------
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
}

/// A set's flags, for the IsSticky/IsBootable/IsDynamic getters.
class ResourceSetFlags {
  const ResourceSetFlags(this.sticky, this.bootable, this.dynamic);
  final bool sticky, bootable, dynamic;
}
