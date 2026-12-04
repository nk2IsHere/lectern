// The localization registry and its Lua names, traced in Minecraft2.exe
// (formats/s2/bindings.md "The boot", "The menus"): the boot's installed
// languages and resource-set names, and the menus' language queries and
// the other names Menu_Main.lua's start calls after the reset to the menu.
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../lua/objects.dart';
import '../scenes/season.dart' show GameExe;
import '../session/session.dart';

/// One `Localization::Language` of `project_localization.prop`'s
/// "Loc: Languages" (the exe's language registry, loaded at start).
class LocLanguage {
  LocLanguage({
    required this.crc,
    required this.name,
    required this.displayText,
    required this.audioSet,
    required this.subgroups,
    required this.syncFS,
    required this.audioSyncFS,
    required this.version,
    required this.flags,
  });
  final int crc;

  /// `mName` (LocalizationGetLanguageStringName), `mDisplayText`.
  final String name, displayText;
  final String audioSet;
  final Map<String, String> subgroups;

  /// `mPlatformToSyncFSLocation` and `mPlatformToSubgroupToAudioSyncFSLocation`.
  final Map<String, String> syncFS;
  final Map<String, Map<String, String>> audioSyncFS;

  /// `mVersionNumber`.
  final int version;

  /// `mFlags`: bit 2 installed (LocalizationSetInstalled), bit 3
  /// bidirectional.
  int flags;

  bool get installed => flags & 4 != 0;
}

Map<String, String> _strings(Object? v) => {
  for (final e in ((v as Map?)?[r'$map'] as List? ?? const []).cast<List>())
    e[0] as String: e[1] as String,
};

/// The registry in the map's order (by Symbol, as the exe's std::map). A
/// language whose resource set exists is installed from the start: the boot
/// lists all nine, where the data marks English alone. [ORACLE2 boot values]
List<LocLanguage> locLanguages(GameSession s) {
  final set = s.runtime.props.resource('project_localization.prop');
  final v = set?.get(symbolOfLua('Loc: Languages'))?.value;
  final out = <LocLanguage>[];
  if (v is! Map) return out;
  for (final e in (v[r'$map'] as List? ?? const []).cast<List>()) {
    final key = (e[0] as Map)[r'$sym'] as String;
    final lang = e[1] as Map;
    final crc = PropertyStore.parseKey(key);
    final flags = (lang['mFlags'] as num?)?.toInt() ?? 0;
    out.add(
      LocLanguage(
        crc: crc,
        name: lang['mName'] as String? ?? '',
        displayText: lang['mDisplayText'] as String? ?? '',
        audioSet: lang['mAudioResourceSetName'] as String? ?? '',
        subgroups: _strings(lang['mSubgroupToResourceSetName']),
        syncFS: _strings(lang['mPlatformToSyncFSLocation']),
        audioSyncFS: {
          for (final p
              in ((lang['mPlatformToSubgroupToAudioSyncFSLocation']
                              as Map?)?[r'$map']
                          as List? ??
                      const [])
                  .cast<List>())
            p[0] as String: _strings(p[1]),
        },
        version: (lang['mVersionNumber'] as num?)?.toInt() ?? 0,
        flags: s.resourceSets.bySymbol(crc) != null ? flags | 4 : flags,
      ),
    );
  }
  out.sort((a, b) => _unsigned(a.crc, b.crc));
  return out;
}

int _unsigned(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);

/// The session's registry and each language's scripted properties, kept
/// across the Lua resets as the exe keeps them.
class Localization {
  List<LocLanguage>? languages;
  final states = <int, PropSet>{};
}

// alloc-setup: binds once; its closures are what the scripts call.
void bindLocalizationApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.tracedIn(GameExe.minecraft2);
  final loc = s.localization;
  List<LocLanguage> langs() => loc.languages ??= locLanguages(s);
  LocLanguage? lang(Object? v) {
    final crc = ctx.objects.symbols.luaToSymbol(v);
    for (final l in langs()) {
      if (l.crc == crc) return l;
    }
    return null;
  }

  void list(LuaThread L, Iterable<LocLanguage> ls) {
    final t = LuaTable();
    var i = 1;
    for (final l in ls) {
      t.setInt(i++, ctx.objects.symbols.push(l.crc));
    }
    L.push(t);
  }

  // The installed languages whose resource set exists, in the registry's
  // order, as Symbols.
  b('LocalizationGetAllInstalledLanguages', (L) {
    L.setTop(0);
    list(L, [
      for (final l in langs())
        if (l.installed && s.resourceSets.bySymbol(l.crc) != null) l,
    ]);
    return 1;
  });
  // LocalizationGetDownloadableLanguages(text, platform): the languages
  // with a sync location for the platform that isn't empty, less the
  // installed ones when asking for text, in Symbol order.
  b('LocalizationGetDownloadableLanguages', (L) {
    final text = L.arg(1) != null && L.arg(1) != false;
    final platform = L.toStr(2) ?? '';
    L.setTop(0);
    list(L, [
      for (final l in langs())
        if ((l.syncFS[platform] ?? '').isNotEmpty && !(text && l.installed)) l,
    ]);
    return 1;
  });
  // The getters push nil for a language the registry lacks.
  void field(String name, Object? Function(LocLanguage l) get) => b(name, (L) {
    final l = lang(L.arg(1));
    L.setTop(0);
    L.push(l == null ? null : get(l));
    return 1;
  });
  field('LocalizationGetDisplayText', (l) => l.displayText);
  field('LocalizationGetLanguageStringName', (l) => l.name);
  field('LocalizationGetAudioResourceSetName', (l) => l.audioSet);
  field('LocalizationGetFlags', (l) => l.flags.toDouble());
  field('LocalizationIsBidirectional', (l) => l.flags & 8 != 0);
  // Both read the same field of the language: the audio version number is
  // the text's.
  field('LocalizationGetTextVersionNumber', (l) => l.version.toDouble());
  field('LocalizationGetAudioVersionNumber', (l) => l.version.toDouble());
  // The language's set for a subgroup (the group's text: 201 → "201");
  // "" for a group it lacks.
  b('LocalizationGetSubgroupResourceSetName', (L) {
    final l = lang(L.arg(1));
    final g = L.toStr(2) ?? '';
    L.setTop(0);
    L.push(l == null ? null : l.subgroups[g] ?? '');
    return 1;
  });
  // The platform's sync location, "" for a platform the language lacks.
  b('LocalizationGetSyncFSLocation', (L) {
    final l = lang(L.arg(1));
    final p = L.toStr(2) ?? '';
    L.setTop(0);
    L.push(l == null ? null : l.syncFS[p] ?? '');
    return 1;
  });
  // A subgroup's audio location on the platform, "" when missing.
  b('LocalizationGetAudioSyncFSLocation', (L) {
    final l = lang(L.arg(1));
    final p = L.toStr(2) ?? '', g = L.toStr(3) ?? '';
    L.setTop(0);
    L.push(l == null ? null : l.audioSyncFS[p]?[g] ?? '');
    return 1;
  });
  // The platform's subgroup → audio location table.
  b('LocalizationGetAudioSyncFSLocations', (L) {
    final l = lang(L.arg(1));
    final p = L.toStr(2) ?? '';
    L.setTop(0);
    if (l == null) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (final MapEntry(:key, :value)
        in (l.audioSyncFS[p] ?? const <String, String>{}).entries) {
      t.set(key, value);
    }
    L.push(t);
    return 1;
  });
  // Sets or clears the installed bit.
  b('LocalizationSetInstalled', (L) {
    final l = lang(L.arg(1));
    final on = L.arg(2) != null && L.arg(2) != false;
    L.setTop(0);
    if (l != null) l.flags = on ? l.flags | 4 : l.flags & ~4;
    return 0;
  });
  // The language's scripted properties: the exe keeps a PropertySet per
  // language in the prefs' "Loc: Language States", made on first ask with
  // module_localization_language_state.prop as its parent; the port keeps
  // them for the session.
  b('LocalizationGetScriptedProperties', (L) {
    final crc = ctx.objects.symbols.luaToSymbol(L.arg(1));
    L.setTop(0);
    final set = loc.states.putIfAbsent(crc, () {
      final st = s.runtime.props.detached('language state');
      final parent = s.runtime.props.resource(
        'module_localization_language_state.prop',
      );
      if (parent != null) st.addParent(parent);
      return st;
    });
    L.push(ctx.propSetTable(set));
    return 1;
  });

  // The text after the name's last dot, "" without one, in both exes
  // [ORACLE ep101 adv_forestTreehouse].
  ctx.api.bind('FileGetExtension', (L) {
    final name = L.toStr(1) ?? '';
    L.setTop(0);
    final dot = name.lastIndexOf('.');
    L.push(dot < 0 ? '' : name.substring(dot + 1));
    return 1;
  });
  // The bytes the cloud store keeps for a location, 0 without its manager;
  // the port keeps none. GameApp.exe answers 0 too
  // [ORACLE ep101 adv_forestTreehouse].
  ctx.api.bind('NetworkAPICloudCheckLocalSize', (L) {
    L.setTop(0);
    L.push(0.0);
    return 1;
  });
  // True on Windows 8 or later with the TTMediaEngine library loaded; the
  // port plays no streamed video, so false (a ruling).
  b('PlatformSupportsHLSVideo', (L) {
    L.setTop(0);
    L.push(false);
    return 1;
  });
}
