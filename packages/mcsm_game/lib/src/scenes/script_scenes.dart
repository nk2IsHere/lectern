// The 3D scenes the game's scripts name in string literals, for the
// player's loads ahead of a scene's open: a menu's script opens a scene it
// names (Menu_Main.lua's `kKeyArtScene`), and a script that owns a UI scene
// (`local kScene = "ui_menuPause.scene"`) leads to the scripts it names
// (Menu_Pause.lua's `SubProject_Switch("Menu", "Menu_Main.lua")`).

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// Per script of a slice's decompiled views (`scripts/view/*.lua`, by
/// lower-case stem): the scene it owns (`local kScene = "…"`), the slice's
/// scenes it names, the scripts it names, the chores it names and the
/// dialogs it names.
typedef ScriptNames =
    Map<
      String,
      (String?, List<String>, List<String>, List<String>, List<String>)
    >;

/// Reads [root]'s script views (on a worker: ~270 files): a pure function
/// of the files.
ScriptNames readScriptNames(String root) {
  final views = sliceEntries(root, 'scripts/view');
  final sceneFiles = sliceEntries(root, 'scenes');
  if (views.isEmpty || sceneFiles.isEmpty) return {};
  final scenes = <String, String>{
    for (final e in sceneFiles)
      if (e.file != null && e.rel.endsWith('.fscene'))
        _stem(e.file!.baseName, '.fscene').toLowerCase():
            '${_stem(e.file!.baseName, '.fscene')}.scene',
  };
  final files = {
    for (final e in views)
      if (e.file != null && e.rel.endsWith('.lua'))
        _stem(e.file!.baseName, '.lua').toLowerCase(): e.file!,
  };
  final quoted = RegExp(r'"([^"\\]+)"');
  final owner = RegExp(r'local kScene = "([^"]+)"');
  final ScriptNames out = {};
  for (final MapEntry(key: stem, value: f) in files.entries) {
    final text = f.readAsString();
    final named = <String>{}, scripts = <String>{}, chores = <String>{};
    final dialogs = <String>{};
    for (final m in quoted.allMatches(text)) {
      final s = m[1]!.toLowerCase();
      if (s.endsWith('.chore')) chores.add(m[1]!);
      if (s.endsWith('.dlog')) dialogs.add(m[1]!);
      if (scenes[_stem(s, '.scene')] case final scene?) named.add(scene);
      final script = _stem(s, '.lua');
      if (script != stem && files.containsKey(script)) scripts.add(script);
    }
    final own = owner.firstMatch(text)?[1]?.toLowerCase();
    out[stem] = (
      own == null ? null : scenes[_stem(own, '.scene')],
      [...named],
      [...scripts],
      [...chores],
      [...dialogs],
    );
  }
  return out;
}

/// [readScriptNames] of [root] as a worker's job (a top-level function:
/// the job captures only the slice's seed).
ScriptNames Function() scriptNamesJob(String root) {
  final seed = SliceSeed.of(root);
  return () => readScriptNames(seed.adopt());
}

String _stem(String name, String ext) => name.toLowerCase().endsWith(ext)
    ? name.substring(0, name.length - ext.length)
    : name;

/// The 3D scenes a scene's own scripts lead to ([names] from
/// [readScriptNames]): those the scripts owning [scene] name, and those
/// the scripts they name name, but [scene] itself.
List<String> scriptScenesOf(SliceIndex slice, ScriptNames names, String scene) {
  final lower = scene.toLowerCase();
  bool is3d(String s) => slice.sceneList.any(
    (e) => e.kind == '3d' && e.name.toLowerCase() == s.toLowerCase(),
  );
  final out = <String>{};
  void add(String script) {
    for (final s in names[script]?.$2 ?? const <String>[]) {
      if (s.toLowerCase() != lower && is3d(s)) out.add(s);
    }
  }

  for (final MapEntry(key: stem, value: (own, _, scripts, _, _))
      in names.entries) {
    if (own?.toLowerCase() != lower) continue;
    add(stem);
    scripts.forEach(add);
  }
  return [...out];
}

/// The chores the scripts that open [scenes] name ([readScriptNames]):
/// the scripts naming one of [scenes] (Menu_Main.lua's `kKeyArtChore`
/// with its `kKeyArtScene`), read ahead with the scene.
List<String> scriptChoresOf(ScriptNames names, Iterable<String> scenes) {
  final lower = {for (final s in scenes) s.toLowerCase()};
  return [
    for (final (_, named, _, chores, _) in names.values)
      if (named.any((s) => lower.contains(s.toLowerCase()))) ...chores,
  ];
}

/// The dialogs the scripts owning [scene] name ([readScriptNames]): the
/// scene's own script sets its dialog by name at its setup
/// (BeaconTownTwisted.lua's `Game_SetSceneDialog("env_…_hunt.dlog")`, one
/// per act).
List<String> scriptDialogsOf(ScriptNames names, String scene) {
  final lower = scene.toLowerCase();
  return [
    for (final (own, _, _, _, dialogs) in names.values)
      if (own?.toLowerCase() == lower) ...dialogs,
  ];
}
