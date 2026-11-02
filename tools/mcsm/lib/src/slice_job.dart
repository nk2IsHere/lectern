import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:fmod_bank/fmod_bank.dart' show FevBank, StringTable;
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';

import 'bank_map.dart';
import 'episode_profile.dart';
import 'glb_check.dart';
import 'exe_reg_table.dart';
import 'lua_names.dart';
import 'slice_audit.dart';
import 'slice_choice_logs.dart';
import 'slice_particles.dart';
import 'slice_scripts.dart';
import 'slice_season.dart';
import 'slice_audio.dart';
import 'util.dart';

/// [SliceInput] over a mounted VFS: parses files on demand, caching props (re-read often).
class VfsSliceInput implements SliceInput {
  VfsSliceInput(this.vfs, this.names, {this.gated, MetaTypeRegistry? registry})
    : reg = registry ?? MetaTypeRegistry.s1;
  final GameVfs vfs;
  final SymbolNames names;
  final _props = <String, Object?>{};

  /// The season's descriptors (S1 unless given).
  final MetaTypeRegistry reg;

  /// Files outside this boot that another project's boot holds (the main
  /// menu's, [MenuFiles]): resolved from that boot's mount. The slice keeps
  /// them, and the game loads them only while their set is enabled.
  final MenuFiles? gated;

  FileCopy? _resolve(String name) => vfs.resolve(name) ?? gated?.resolve(name);

  /// [name] parsed; an [ExeCannotLoadError] when the exe can't load it (it
  /// holds a class the exe has no description for), so the slice treats it
  /// as the game does: missing.
  MetaFile? file(String name) {
    final c = _resolve(name);
    if (c == null) return null;
    final f = MetaFile.parse(c.open(), reg);
    if (f.exeLoadFailure case final why?) {
      throw ExeCannotLoadError(why, source: name);
    }
    return f;
  }

  @override
  Object? root(String name) {
    final low = name.toLowerCase();
    if (low.endsWith('.prop')) {
      return _props.putIfAbsent(low, () => file(name)?.root);
    }
    return file(name)?.root;
  }

  @override
  String? nameOf(int crc) => names.nameOf(crc) ?? gated?.nameOf(crc);

  /// Raw bytes of [name] (non-MetaStream files: voice, banks).
  Uint8List? bytesOf(String name) {
    final c = _resolve(name);
    return c?.open().read(0, c.entry.size);
  }
}

/// The files the main menu loads that an episode's boot doesn't hold.
///
/// Every episode's slice also holds the main menu the episode ends in
/// (`Game_EndEpisode("Menu", "Menu_Main")`), whose `SubProject_Switch`
/// enables the Menu project's sets: Menu.prop's `SubProject - Resource
/// Sets` = {Minecraft101, UI} (the set diff disables the episode's own).
/// The key art (adv_keyArt101.scene) names files only Minecraft101 holds:
/// the TownFair crowd's "Walk Animation - Idle" chores
/// (adv_townFairHall_genericMaleA/B.chore), which the exe plays on the
/// GenericMaleFair/GenericFemaleFair agents at the menu [ORACLE 2026-10-27,
/// VM 1]. These are the files of the menu scenes' closure in the Menu boot
/// that this boot can't resolve, each with the set the game needs enabled to
/// load it ([sets]: the set its archive belongs to, or for a patch set the
/// set owning its destination).
class MenuFiles {
  MenuFiles(this.vfs, this.names, this.sets);
  final GameVfs vfs;
  final SymbolNames names;

  /// File name (as named) → the set that makes it loadable.
  final Map<String, String> sets;
  late final _byLower = {for (final k in sets.keys) k.toLowerCase(): k};
  late final _crcs = {for (final k in sets.keys) crc64OfName(k): k};

  FileCopy? resolve(String name) =>
      _byLower.containsKey(name.toLowerCase()) ? vfs.resolve(name) : null;
  String? nameOf(int crc) => _crcs[crc];
}

class SliceResult {
  SliceResult(
    this.dir,
    this.converted,
    this.failed,
    this.unresolved, {
    this.clipGaps = 0,
  });
  final String dir;
  final int converted, failed, unresolved;

  /// `audit.json`'s count: clips the game can play that the slice lacks.
  final int clipGaps;
}

/// The members of [families] that hold one of [meshes], less those.
List<String> _altMeshes(Iterable<String> meshes, List<Set<String>> families) {
  final own = {for (final m in meshes) m.toLowerCase()};
  final out = <String>{};
  for (final f in families) {
    if (!f.any((n) => own.contains(n.toLowerCase()))) continue;
    for (final n in f) {
      if (!own.contains(n.toLowerCase())) out.add(n);
    }
  }
  return out.toList()..sort();
}

String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// The props, chores, dialogs, animations, input maps, textures and walk
/// boxes Lua names by string: each constant as given (when it has one of
/// those extensions) or with the extension appended, when [exists] (the
/// mount resolves it).
Set<String> luaNamedFiles(
  Iterable<String> constants,
  bool Function(String) exists,
) {
  const exts = ['.prop', '.chore', '.dlog', '.anm', '.imap', '.d3dtx', '.wbox'];
  return {
    for (final c in constants)
      for (final n in [
        if (exts.any(c.toLowerCase().endsWith)) c,
        if (!c.contains('.'))
          for (final e in exts) '$c$e',
      ])
        if (exists(n)) n,
  };
}

/// Files Lua builds by concatenation (REPORT-sp4f-montage Q4:
/// `"ui_action_promptShow" .. "Timed" .. "Keyboard" .. dir`): for each
/// constant of at least 16 characters with an underscore, the chores,
/// meshes, animations and props named the constant plus an alphanumeric
/// suffix (at most 24 characters), at most 64 per constant — every QTE
/// prompt variant (keyboard, facebutton, timed, touch).
Set<String> luaFamilyFiles(
  Iterable<String> constants,
  Iterable<String> files,
) => {for (final f in luaFamilies(constants, files).values) ...f};

/// [luaFamilyFiles] by family: the lower-cased constant → its files.
Map<String, Set<String>> luaFamilies(
  Iterable<String> constants,
  Iterable<String> files,
) {
  const exts = ['.chore', '.d3dmesh', '.anm', '.prop'];
  final byLower = <String, String>{for (final f in files) f.toLowerCase(): f};
  final suffix = RegExp(r'^[A-Za-z0-9]{1,24}$');
  final out = <String, Set<String>>{};
  for (final c in constants) {
    if (c.length < 16 ||
        !c.contains('_') ||
        c.contains('.') ||
        c.contains(' ')) {
      continue;
    }
    final prefix = c.toLowerCase();
    final family = <String>{};
    for (final MapEntry(key: low, value: f) in byLower.entries) {
      if (!low.startsWith(prefix)) continue;
      final ext = exts.where(low.endsWith).firstOrNull;
      if (ext == null) continue;
      final mid = low.substring(prefix.length, low.length - ext.length);
      if (suffix.hasMatch(mid)) family.add(f);
    }
    if (family.isNotEmpty && family.length <= 64) {
      (out[prefix] ??= {}).addAll(family);
    }
  }
  return out;
}

/// Textures Lua names inside a Text2 image tag built by concatenation:
/// UI_Legend.lua's `"<ui_legend_" .. buttonName .. ".d3dtx: " .. pos ..
/// ">"`, the legend's button glyphs (faceButtonLeft/Up/Right, the shoulder
/// buttons…). For each constant that is a tag's start (`<` and a name
/// prefix, no dot or space), the textures named the prefix plus an
/// alphanumeric suffix (at most 24 characters), at most 64 per constant.
Set<String> luaTagTextures(Iterable<String> constants, Iterable<String> files) {
  final tag = RegExp(r'^<([A-Za-z][A-Za-z0-9_]{3,})$');
  final suffix = RegExp(r'^[A-Za-z0-9]{1,24}\.d3dtx$', caseSensitive: false);
  final out = <String>{};
  for (final c in constants) {
    final m = tag.firstMatch(c);
    if (m == null) continue;
    final prefix = m[1]!.toLowerCase();
    final family = [
      for (final f in files)
        if (f.toLowerCase().startsWith(prefix) &&
            suffix.hasMatch(f.substring(prefix.length)))
          f,
    ];
    if (family.length <= 64) out.addAll(family);
  }
  return out;
}

/// Dialogs Lua names by a constant plus a number: Credits.lua's
/// `FileSetExtension("ui_credits" .. episodeNumber, "dlog")`, the closing
/// credits Menu_EndEpisode runs (Menu_ShowCreditsEnd("108")) and the main
/// menu's Credits list (100 + i). For each constant with an underscore and
/// no dot or space, the dialogs named it plus 1–4 digits.
Set<String> luaNumberedDialogs(
  Iterable<String> constants,
  Iterable<String> files,
) {
  final byPrefix = <String, List<String>>{};
  final numbered = RegExp(r'^(.*?)[0-9]{1,4}\.dlog$', caseSensitive: false);
  for (final f in files) {
    if (numbered.firstMatch(f) case final m?) {
      (byPrefix[m[1]!.toLowerCase()] ??= []).add(f);
    }
  }
  return {
    for (final c in constants)
      if (c.contains('_') && !c.contains('.') && !c.contains(' '))
        ...?byPrefix[c.toLowerCase()],
  };
}

/// Files Lua names through `string.format` patterns: a string constant with
/// `%s`/`%d` and one of the Lua-named extensions (Crafting.lua's
/// `"skM1_crafting%s.chore"`, the slot chores that place an item on the
/// table; ItemPlacement.lua's `"skM1_%s%s.chore"` with the agent group
/// `"ItemPlacement"` or a dialog's `ItemPlacement_SetAgentGroup(
/// "anvilPlacement")`). A pattern matching at most 64 of [files] takes them
/// all; a broader one is narrowed by putting each of [narrowers] (the
/// script's own constants and the dialogs' literals) in for its first
/// field, keeping each narrowed pattern that matches 1–64 files. `%s`
/// matches letters, digits and underscores, `%d` digits; case-blind.
Set<String> luaFormatFiles(
  Iterable<(String, Iterable<String>)> patterns,
  Iterable<String> files,
) {
  const exts = ['.prop', '.chore', '.dlog', '.anm', '.imap', '.d3dtx', '.wbox'];
  const cap = 64;
  final fileList = files.toList();
  final field = RegExp('%[sd]');
  RegExp regexOf(String p) {
    final b = StringBuffer('^');
    var at = 0;
    for (final m in field.allMatches(p)) {
      b.write(RegExp.escape(p.substring(at, m.start)));
      b.write(m[0] == '%d' ? '[0-9]+' : '[A-Za-z0-9_]+');
      at = m.end;
    }
    b
      ..write(RegExp.escape(p.substring(at)))
      ..write(r'$');
    return RegExp(b.toString(), caseSensitive: false);
  }

  final out = <String>{};
  final identifier = RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,}$');
  for (final (p, narrowers) in patterns) {
    if (!field.hasMatch(p) || !exts.any(p.toLowerCase().endsWith)) continue;
    // A literal prefix before the first field keeps the scan cheap.
    final prefix = p.substring(0, p.indexOf(field)).toLowerCase();
    final rx = regexOf(p);
    final hits = [
      for (final f in fileList)
        if (f.toLowerCase().startsWith(prefix) && rx.hasMatch(f)) f,
    ];
    if (hits.isEmpty) continue;
    if (hits.length <= cap) {
      out.addAll(hits);
      continue;
    }
    final first = field.firstMatch(p)!;
    for (final n in {...narrowers}) {
      if (!identifier.hasMatch(n)) continue;
      final q = p.replaceRange(first.start, first.end, n);
      final qx = regexOf(q);
      final narrowed = [
        for (final f in hits)
          if (qx.hasMatch(f)) f,
      ];
      if (narrowed.isNotEmpty && narrowed.length <= cap) out.addAll(narrowed);
    }
  }
  return out;
}

/// An episode's scenes (plan episode-m0a Task 1), from its data: the 3D
/// scenes of `logic_game_locations.prop` "Script to Scene Map" in map
/// order, the dialog → scene map, and the main scene (the scene of the
/// set config's "Episode - First Script").
class EpisodeScenes {
  EpisodeScenes(this.main, this.scenes, this.dialogs, [this.chainScenes]);
  final String main;
  final List<String> scenes;
  final Map<String, String> dialogs;

  /// Dialog → the scenes its node chains preload ("Preload - Scene for
  /// Node Chain", SceneLoader.lua): Ep102's recap adds the Ep101 scenes
  /// (adv_townFairHall101.scene, …) one chain at a time.
  final Map<String, List<String>>? chainScenes;
}

/// The String values of [key] in every PropertySet inside [o] (a dialog's
/// node user props), in stream order.
void _propStrings(Object? o, int key, List<String> out) {
  switch (o) {
    case MetaPropertySet p:
      for (final g in p.groups) {
        for (final (k, v) in g.entries) {
          if (k == key && v is String) out.add(v);
          _propStrings(v, key, out);
        }
      }
      _propStrings(p.embedded, key, out);
    case MetaObject m:
      for (final v in m.fields.values) {
        _propStrings(v, key, out);
      }
      for (final v in m.extra.values) {
        _propStrings(v, key, out);
      }
    case List l:
      for (final v in l) {
        _propStrings(v, key, out);
      }
    case MetaMap m:
      for (final (k, v) in m.entries) {
        _propStrings(k, key, out);
        _propStrings(v, key, out);
      }
  }
}

/// [EpisodeScenes] of [set], or null when the mount lacks the location map.
EpisodeScenes? episodeScenes(
  Object? Function(String name) root,
  String? Function(int crc) nameOf,
  String set,
) {
  MetaPropertySet? load(int crc) {
    final n = nameOf(crc);
    final r = n == null ? null : root(n);
    return r is MetaPropertySet ? r : null;
  }

  final chain = PropChain(load);
  final locations = root('logic_game_locations.prop');
  if (locations is! MetaPropertySet) return null;
  Map<String, String> mapOf(String key) => {
    if (chain.lookup(locations, key)?.value case final MetaMap m)
      for (final (k, v) in m.entries)
        if (k is String && v is String) k: v,
  };
  final scripts = mapOf('Script to Scene Map');
  final scenes = <String>[];
  for (final s in scripts.values) {
    if (!scenes.any((x) => x.toLowerCase() == s.toLowerCase())) scenes.add(s);
  }
  if (scenes.isEmpty) return null;
  final config = root('$set.prop');
  final first = config is MetaPropertySet
      ? chain.lookup(config, 'Episode - First Script')?.value
      : null;
  final main = first is String
      ? scripts.entries
            .where((e) => e.key.toLowerCase() == first.toLowerCase())
            .map((e) => e.value)
            .firstOrNull
      : null;
  final dialogs = mapOf('Dialog to Scene Map');
  // Scenes a dialog's node chains preload and add (SceneLoader_Init reads
  // "Preload - Scene for Node Chain" off each "Cutscenes" chain head and
  // SceneAdds them in turn): 3D scenes of the episode too.
  final preloadKey = crc64OfName('Preload - Scene for Node Chain');
  final chainScenes = <String, List<String>>{};
  for (final d in dialogs.keys) {
    final named = <String>[];
    _propStrings(root(d), preloadKey, named);
    for (var n in named) {
      if (n.isEmpty) continue;
      if (!n.toLowerCase().endsWith('.scene')) n = '$n.scene';
      if (root(n) == null) continue;
      final list = chainScenes[d] ??= [];
      if (!list.any((x) => x.toLowerCase() == n.toLowerCase())) list.add(n);
      if (!scenes.any((x) => x.toLowerCase() == n.toLowerCase())) {
        scenes.add(n);
      }
    }
  }
  return EpisodeScenes(main ?? scenes.first, scenes, dialogs, chainScenes);
}

/// [MenuFiles] for an episode slice: the Menu project's boot ([episodeProfile]
/// of `Menu`), the scenes the Menu set's own scripts name by string
/// (Menu_Main.lua's adv_keyArt101.scene, the diorama and character-select
/// scenes) walked in it, and of their closure the files [episodeNames]
/// can't name. Null when the Menu boot enables nothing the episode's
/// doesn't, or holds no such file.
MenuFiles? menuFiles(
  GameInstall inst,
  EpisodeProfile episode,
  JesseVoice jesse,
  SymbolNames episodeNames,
  String language,
) {
  final EpisodeProfile menu;
  try {
    menu = episodeProfile(
      inst,
      'Menu',
      jesse: jesse,
      registry: MetaTypeRegistry.of(inst.profile),
    );
  } on UsageException {
    return null;
  }
  final extra = menu.enabledSets.difference({
    ...episode.enabledSets,
    episode.episodeSet,
  });
  if (extra.isEmpty) return null;
  final vfs = menu.mount(inst);
  final names = MapSymbolNames([for (final c in vfs.allCopies()) c.first.name]);
  // The set a copy needs enabled: its own, or a patch's destination owner.
  String? gate(FileCopy c) {
    final set = c.mount.set;
    if (set == null) return null;
    if (set.enableMode != EnableMode.constant) return set.setName;
    for (final d in vfs.sets) {
      if (d.logicalName == set.logicalDestination) return d.setName;
    }
    return null;
  }

  final menuScripts = <String>{
    for (final copies in vfs.allCopies())
      if (copies.first.name.toLowerCase().endsWith('.lua') &&
          gate(copies.first) == 'Menu')
        copies.first.name.toLowerCase(),
  };
  final scenes = <String>{
    for (final sc in luaScripts(vfs, inst.cipher))
      if (menuScripts.contains(sc.script.toLowerCase()))
        for (final c in sc.strings)
          if (c.toLowerCase().endsWith('.scene') && vfs.resolve(c) != null) c,
  }.toList()..sort();
  if (scenes.isEmpty) {
    vfs.close();
    return null;
  }
  final g = SliceWalk(
    VfsSliceInput(vfs, names, registry: MetaTypeRegistry.of(inst.profile)),
    language: language,
  ).walk(scenes.first, addedScenes: scenes.skip(1).toList());
  final sets = <String, String>{};
  for (final files in g.files.values) {
    for (final f in files) {
      if (episodeNames.nameOf(crc64OfName(f)) != null) continue;
      final c = vfs.resolve(f);
      final set = c == null ? null : gate(c);
      if (set != null && extra.contains(set)) sets[f] = set;
    }
  }
  if (sets.isEmpty) {
    vfs.close();
    return null;
  }
  return MenuFiles(vfs, names, sets);
}

/// An episode slice's directory name: `ep<number>` from the set's trailing
/// digits (Minecraft101 → ep101), else the set's name.
String episodeSliceName(String set) {
  final m = RegExp(r'(\d+)$').firstMatch(set);
  return m == null ? set : 'ep${m[1]}';
}

/// Converts [scene]'s reference closure into `<outRoot>/slices/<scene stem>/` with a
/// manifest (plan 2d-1). Files are converted one at a time; nothing is mass-exported.
///
/// A null [scene] slices [episodeSet]'s whole episode ([EpisodeScenes]):
/// every 3D scene walked like the main one, its agents tagged with their
/// scene, one `.fscene` per 3D scene, and every `ui_*`/`logic*` scene of the
/// boot added, into `slices/<[episodeSliceName]>/`.
SliceResult runSlice({
  required String installDir,
  String? scene,
  required String outRoot,
  String language = 'english',
  String? episodeSet,
  JesseVoice jesse = JesseVoice.male,
  List<String> addedScenes = const [],
  String? unluacJar,
  GameProfile? season,
}) {
  final inst = GameInstall.open(installDir, season: season);
  final reg = MetaTypeRegistry.of(inst.profile);
  if (scene == null && episodeSet == null) {
    throw UsageException('a whole-episode slice needs --episode', '');
  }
  // Mount what the game loads for this scene's episode (plan 2h); scenes held by
  // no episode set (menus) keep the global view.
  final episode = episodeSet ?? inferEpisodeSet(inst, scene!);
  final profile = episode == null
      ? null
      : episodeProfile(inst, episode, jesse: jesse, registry: reg);
  final vfs = profile?.mount(inst) ?? GameVfs.mount(inst, tolerant: true);
  final fileNames = [for (final c in vfs.allCopies()) c.first.name];
  final syms = MapSymbolNames(fileNames);
  EpisodeScenes? ep;
  if (scene == null) {
    ep = episodeScenes(
      (n) => VfsSliceInput(vfs, syms, registry: reg).root(n),
      syms.nameOf,
      episode!,
    );
    if (ep == null) {
      vfs.close();
      throw UsageException(
        'the $episode boot has no logic_game_locations.prop "Script to Scene Map"',
        '',
      );
    }
    final missing = ep.scenes.where((s) => vfs.resolve(s) == null).toList();
    if (missing.isNotEmpty) {
      vfs.close();
      throw UsageException(
        '${missing.join(', ')} not in the $episode boot',
        '',
      );
    }
    // The UI and logic scenes the episode's Lua adds: every one the boot holds.
    addedScenes = [
      ...addedScenes,
      for (final f in [...fileNames]..sort())
        if (f.toLowerCase().endsWith('.scene') &&
            (f.toLowerCase().startsWith('ui_') ||
                f.toLowerCase().startsWith('logic')) &&
            !addedScenes.any((a) => a.toLowerCase() == f.toLowerCase()))
          f,
    ];
  }
  final main = scene ?? ep!.main;
  if (profile != null && vfs.resolve(main) == null) {
    vfs.close();
    throw UsageException('$main is not in the ${profile.episodeSet} boot', '');
  }
  // Names of every archive entry, for reporting and for the records' symbol names;
  // resolution itself stays within the boot ([syms]).
  final List<String> allNames;
  if (profile == null) {
    allNames = fileNames;
  } else {
    final all = GameVfs.mount(inst, tolerant: true);
    allNames = [for (final c in all.allCopies()) c.first.name];
    all.close();
  }
  final allSyms = MapSymbolNames(allNames);
  final early = <String>[
    if (profile == null)
      'no episode set holds $main: the global mount is used and --jesse is not applied',
  ];
  List<String> exeNames;
  Uint8List? exeBytes;
  try {
    exeBytes = inst.readExecutable();
    exeNames = SymbolTable.fromExecutable(exeBytes).names.toList();
  } on FileSystemException {
    exeNames = const [];
  }
  final recordNames = MapSymbolNames([...allNames, ...exeNames]);
  final scripts = luaScripts(vfs, inst.cipher).toList();
  final luaConstants = {for (final s in scripts) ...s.strings};
  // The main menu the episode ends in loads from the Menu project's boot.
  final menu = profile == null || scene != null
      ? null
      : menuFiles(inst, profile, jesse, syms, language);
  final input = VfsSliceInput(vfs, syms, gated: menu, registry: reg);
  // Scenes the Lua names by string that the boot holds, walked as the
  // episode's 3D scenes: Menu_Main.lua's key art (adv_keyArt101.scene),
  // which MenuUtils_AddScene waits for — without it the main menu after an
  // episode's credits (Game_EndEpisode("Menu", "Menu_Main")) never shows.
  if (ep != null) {
    for (final c in [...luaConstants]..sort()) {
      if (!c.toLowerCase().endsWith('.scene') || vfs.resolve(c) == null) {
        continue;
      }
      final low = c.toLowerCase();
      if (ep.scenes.any((x) => x.toLowerCase() == low) ||
          addedScenes.any((x) => x.toLowerCase() == low)) {
        continue;
      }
      ep.scenes.add(c);
    }
  }
  // Every dialog's script literals (the agent groups a dialog hands to
  // Lua's format patterns: ItemPlacement_SetAgentGroup("anvilPlacement")).
  final dialogLiterals = <String>{
    for (final f in fileNames)
      if (f.toLowerCase().endsWith('.dlog'))
        ...dlogScriptLiterals(input.root(f)),
  };
  // Prop callbacks: the chores the script defining each global function
  // names (CombatZombieAI.lua's ZombieHit → its hit-react chore), played on
  // the agents whose props name the function.
  final luaCallbacks = luaCallbackChores(
    scripts,
    (n) => vfs.resolve(n) != null,
  );
  // Mesh families Lua swaps between by name (a prompt icon's "D3D Mesh":
  // ui_action_promptKeyboard<Key>): each member mesh gets the others as
  // alternates in the scene (SP4f).
  final meshFamilies = [
    for (final f in luaFamilies(luaConstants, fileNames).values)
      if (f.any((n) => n.toLowerCase().endsWith('.d3dmesh')))
        {
          for (final n in f)
            if (n.toLowerCase().endsWith('.d3dmesh')) n,
        },
  ];
  // Files each mounted set maps, by set name (every copy, not only winners).
  final setFiles = <String, Set<String>>{};
  for (final copies in vfs.allCopies()) {
    for (final c in copies) {
      final set = c.mount.set?.setName;
      if (set != null) (setFiles[set] ??= {}).add(c.name);
    }
  }
  final locationOf = {for (final d in vfs.sets) d.setName: d.logicalName};
  // Props the boot reads (REPORT-boot Q4, Q6): those the game's Lua names
  // by string (project_audio, resourceSets, …), every set's config prop
  // (`<set>.prop`), and the `<Project>` location's props (project.prop, the
  // prefs' parent chain; ResourceLocationGetNames): walked as extra roots.
  final luaProps = <String>{
    ...luaNamedFiles([
      ...luaConstants,
      for (final d in vfs.sets) d.setName,
    ], (n) => vfs.resolve(n) != null),
    for (final MapEntry(key: set, value: files) in setFiles.entries)
      if (locationOf[set] == '<Project>')
        for (final f in files)
          if (f.toLowerCase().endsWith('.prop')) f,
    // prefs "Agent Map" (project_general): ActorToAgent's actor → agent map.
    if (vfs.resolve('_agents.amap') != null) '_agents.amap',
    // Files Lua names by concatenation (the QTE prompts' keyboard chores and
    // meshes).
    ...luaFamilyFiles(luaConstants, fileNames),
    // Dialogs Lua names by a constant plus a number (the closing credits,
    // ui_credits<episode>.dlog).
    ...luaNumberedDialogs(luaConstants, fileNames),
    // Textures Lua names in a Text2 image tag by concatenation (the
    // legend's button glyphs, ui_legend_<button>.d3dtx).
    ...luaTagTextures(luaConstants, fileNames),
    // Files Lua names by string.format (the crafting and item-placement
    // slot chores).
    ...luaFormatFiles([
      for (final sc in scripts)
        for (final c in sc.strings)
          if (c.contains('%')) (c, [...sc.strings, ...dialogLiterals]),
    ], fileNames),
    // Every input map of the mount: Lua names them by string, in any case
    // and with or without the extension (REPORT-input Q1, plan 4d-2).
    for (final f in fileNames)
      if (f.toLowerCase().endsWith('.imap')) f,
  }.toList()..sort();
  final sliceName = ep == null ? _stem(main) : episodeSliceName(episode!);
  final dir = '$outRoot/slices/${safeFileName(sliceName)}';
  try {
    final g =
        SliceWalk(
          input,
          language: language,
          outsideBoot: profile == null
              ? null
              : (crc) => syms.nameOf(crc) == null ? allSyms.nameOf(crc) : null,
        ).walk(
          main,
          sceneSet: ep?.scenes ?? const [],
          dialogScenes: ep?.dialogs ?? const {},
          dialogChainScenes: ep?.chainScenes ?? const {},
          // UI.lua's init adds ui_overlay.scene over every scene (the fades,
          // REPORT-opening §7.4).
          overlayScenes: [
            if (vfs.resolve('ui_overlay.scene') != null &&
                !addedScenes.any((a) => a.toLowerCase() == 'ui_overlay.scene'))
              'ui_overlay.scene',
          ],
          addedScenes: [
            for (final a in addedScenes)
              if (vfs.resolve(a) != null)
                a
              else
                ?(() {
                  early.add('added scene $a is not in the boot');
                  return null;
                })(),
          ],
          extraRoots: luaProps,
          luaCallbacks: luaCallbacks,
          animCover: (anm, skl) => _animCover(input, anm, skl),
        );
    final assets = <Map<String, Object?>>[];

    void write(String rel, List<int> bytes) => File('$dir/$rel')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    String json(Object? v) => const JsonEncoder.withIndent(' ').convert(v);

    /// Runs [convert] for one asset; records it as converted or failed, never throws.
    void asset(
      String source,
      String kind,
      List<String> Function() convert, {
      Map<String, Object?> extra = const {},
    }) {
      try {
        assets.add({
          'source': source,
          'kind': kind,
          'outputs': convert(),
          'status': 'converted',
          ...extra,
        });
      } catch (e) {
        assets.add({
          'source': source,
          'kind': kind,
          'outputs': <String>[],
          'status': 'failed',
          'error': e is TelltaleFormatError ? e.message : '$e',
          ...extra,
        });
      }
    }

    MetaFile need(String name) =>
        input.file(name) ??
        (throw TelltaleFormatError('missing entry', source: name));

    /// A typed-JSON record of [n] under `json/<ext>/`.
    void record(String n, String ext) => asset(n, 'record', () {
      final f = need(n);
      final rel = 'json/$ext/${safeFileName(n)}.json';
      write(
        rel,
        utf8.encode(
          json(metaFileToJson(f, names: fileSymbolNames(f, recordNames))),
        ),
      );
      return [rel];
    });

    final warnings = <String>[...early];

    // Textures (also gives meshes their sampler state).
    final texInfo = <String, TextureInfo>{};
    // Engine textures the look samples whatever the scene references: the
    // shadow apply's sRandomLookup (plan 3e2, S2 §1c) and the SMAA lookups
    // (sSMAAAreaLookup, sSMAASearchLookup; loaded by 0x4763a5/0x4764e5).
    final textures = {...?g.files['d3dtx']};
    for (final t in const [
      'random_lookup.d3dtx',
      'smaa_area_lookup.d3dtx',
      'smaa_search_lookup.d3dtx',
    ]) {
      if (input.vfs.resolve(t) != null) textures.add(t);
    }
    for (final t in textures.toList()..sort()) {
      asset(t, 'texture', () {
        final info = TextureInfo.fromMeta(need(t));
        texInfo[t.toLowerCase()] = info;
        // With the shipped mip levels (`<stem>.mip<k>.png`), which the look
        // samples as the exe does (D3DTEXF_POINT mips for point-sampled
        // textures) instead of a generated chain.
        final c = convertTexture(info, mips: true);
        final stem = safeFileName(_stem(t));
        write('textures/$stem.png', c.png);
        write('textures/$stem.json', utf8.encode(json(c.sidecar)));
        for (var k = 0; k < c.mips.length; k++) {
          write('textures/$stem.mip${k + 1}.png', c.mips[k]);
        }
        return [
          'textures/$stem.png',
          'textures/$stem.json',
          for (var k = 0; k < c.mips.length; k++)
            'textures/$stem.mip${k + 1}.png',
        ];
      });
    }
    TextureBinding? bind(int crc) {
      final file = syms.nameOf(crc);
      if (file == null) return null;
      final uri = '../textures/${safeFileName(_stem(file))}.png';
      final t = texInfo[file.toLowerCase()];
      return TextureBinding(
        uri,
        nearest: t?.pointSampled ?? false,
        wrapS: (t?.wrapU ?? 1) == 1 ? 'repeat' : 'clamp',
        wrapT: (t?.wrapV ?? 1) == 1 ? 'repeat' : 'clamp',
      );
    }

    // Fonts (Text2's `Text Font`): the glyph table and each page as a PNG.
    for (final n in (g.files['font'] ?? const <String>{}).toList()..sort()) {
      asset(n, 'font', () {
        final c = convertFont(need(n));
        final stem = safeFileName(_stem(n));
        final out = <String>[];
        for (var i = 0; i < c.pages.length; i++) {
          write('fonts/$stem/$i.png', c.pages[i]);
          out.add('fonts/$stem/$i.png');
        }
        write('fonts/$stem.json', utf8.encode(json(c.json)));
        return ['fonts/$stem.json', ...out];
      });
    }

    // LightEnv probes (REPORT-look-re §4): header JSON + the raw blob.
    for (final p in (g.files['probe'] ?? const <String>{}).toList()..sort()) {
      asset(p, 'probe', () {
        final bytes =
            input.bytesOf(p) ??
            (throw TelltaleFormatError('missing entry', source: p));
        final d = LightProbeData.parse(bytes);
        final stem = safeFileName(_stem(p));
        write('probes/$stem.bin', d.blob);
        write(
          'probes/$stem.json',
          utf8.encode(
            json({
              'source': p,
              'version': d.version,
              'tetrahedra': d.tetrahedraCount,
              'probes': d.probeCount,
              'blob': 'probes/$stem.bin',
              'layout': 'tet72 pos12 ray12 sh56',
            }),
          ),
        );
        return ['probes/$stem.json', 'probes/$stem.bin'];
      });
    }

    // Skeletons.
    final skeletons = <String, SkeletonInfo>{};
    SkeletonInfo skeleton(String name) => skeletons.putIfAbsent(
      name.toLowerCase(),
      () => SkeletonInfo.fromMeta(need(name)),
    );
    for (final s in (g.files['skl'] ?? const <String>{}).toList()..sort()) {
      asset(s, 'skeleton', () {
        final skl = skeleton(s);
        final rel = 'skeletons/${safeFileName(_stem(s))}.json';
        write(
          rel,
          utf8.encode(
            json({
              'joints': [
                for (final j in skl.joints)
                  {
                    'name': syms.nameOf(j.name) ?? hex64(j.name),
                    'parent': j.parentIndex,
                    'localPos': j.localPos,
                    'localQuat': j.localQuat,
                    'animTranslationScale': j.animTranslationScale,
                    'resourceGroups': j.resourceGroups,
                    // Where a mirrored resource writes this joint's value
                    // (Skeleton::Entry mMirrorBoneIndex; −1: none).
                    'mirror': j.mirrorBoneIndex,
                  },
              ],
            }),
          ),
        );
        return [rel];
      });
    }

    // Rigs: one per (mesh-list prop, skeleton) among character agents.
    final chain = PropChain((crc) {
      final n = syms.nameOf(crc);
      final r = n == null ? null : input.root(n);
      return r is MetaPropertySet ? r : null;
    });
    // An agent's identity: its name, `@<scene>` when tagged (an episode's
    // scenes can share names with different rigs).
    String agentKey(SliceAgent a) =>
        a.scene == null ? a.name : '${a.name}@${a.scene}';
    final rigOf = <String, String>{}; // agentKey → rig output
    final rigMeshes = <String>{};
    final rigs = <String, SliceAgent>{};
    for (final a in g.agents) {
      if (a.kind != AgentKind.character) continue;
      // Named after the prop that sets the meshes; scene-set meshes are per agent.
      var key = safeFileName(_stem(a.meshProp ?? 'agent_${a.name}'));
      final first = rigs[key];
      if (first != null && first.skeleton != a.skeleton) {
        key = '${key}__${safeFileName(_stem(a.skeleton!))}';
      }
      rigs.putIfAbsent(key, () => a);
      rigOf[agentKey(a)] = 'rigs/$key.glb';
      rigMeshes.addAll(a.meshes.map((m) => m.$1.toLowerCase()));
    }
    for (final MapEntry(key: key, value: a) in rigs.entries) {
      asset(a.meshProp ?? a.name, 'rig', () {
        // Rig visibility = the prop's own defaults; per-agent overrides live in the manifest.
        final prop = a.meshProp == null
            ? null
            : input.root(a.meshProp!) as MetaPropertySet?;
        final glb = convertRigS1(
          skeleton(a.skeleton!),
          [
            for (final (m, _) in a.meshes)
              RigMesh(
                _stem(m),
                MeshS1.fromMeta(need(m)),
                visible:
                    (prop == null
                            ? null
                            : chain
                                  .lookup(prop, 'Mesh ${_stem(m)} - Visible')
                                  ?.value)
                        as bool? ??
                    true,
              ),
          ],
          name: key,
          textures: bind,
          names: syms,
        );
        checkGlb(glb);
        write('rigs/$key.glb', glb);
        return ['rigs/$key.glb'];
      }, extra: {'skeleton': a.skeleton, 'agent': a.name});
    }

    // Rigid meshes: every closure mesh not only used by rigs.
    final rigidUse = {
      for (final a in g.agents)
        if (!rigOf.containsKey(agentKey(a)))
          for (final (m, _) in a.meshes) m.toLowerCase(),
    };
    for (final m in (g.files['d3dmesh'] ?? const <String>{}).toList()..sort()) {
      final low = m.toLowerCase();
      if (rigMeshes.contains(low) && !rigidUse.contains(low)) continue;
      asset(m, 'mesh', () {
        final glb = convertMeshS1(
          MeshS1.fromMeta(need(m)),
          textures: bind,
          names: syms,
        );
        checkGlb(glb);
        final rel = 'meshes/${safeFileName(_stem(m))}.glb';
        write(rel, glb);
        return [rel];
      });
    }

    // Clips: each distinct (animation, skeleton); a skeleton-less agent's
    // clip is a prop clip, its sidecar only, at animations/_props/
    // (REPORT-attachments §7.1).
    const props = '_props';
    // Animations the Lua plays by name (PlayAnimation: QuickTimeEvent_UI's
    // skeleton-less arrows) convert as prop clips (plan 4d-2).
    final animations = [
      ...g.animations,
      for (final a in luaProps.where((n) => n.toLowerCase().endsWith('.anm')))
        if (!g.animations.any(
          (b) =>
              b.skeleton == null &&
              b.animation.toLowerCase() == a.toLowerCase(),
        ))
          AnimBinding(a, null, '', 'lua:$a'),
    ];
    final via = <(String, String), List<String>>{};
    for (final b in animations) {
      (via[(b.animation.toLowerCase(), b.skeleton?.toLowerCase() ?? props)] ??=
              [])
          .add(b.via);
    }
    final firstOf = {
      for (final b in animations)
        (b.animation.toLowerCase(), b.skeleton?.toLowerCase() ?? props): b,
    };
    for (final MapEntry(key: k, value: b) in firstOf.entries) {
      final stem = safeFileName(_stem(b.animation));
      final skl = b.skeleton;
      if (skl == null) {
        asset(b.animation, 'animation', () {
          final sidecar = convertPropAnimationS1(
            AnimationS1.fromMeta(need(b.animation)),
            name: _stem(b.animation),
            names: syms,
          );
          write('animations/$props/$stem.json', utf8.encode(json(sidecar)));
          return ['animations/$props/$stem.json'];
        }, extra: {'skeleton': null, 'via': via[k]});
        continue;
      }
      final sklStem = safeFileName(_stem(skl));
      asset(b.animation, 'animation', () {
        final c = convertAnimationS1(
          AnimationS1.fromMeta(need(b.animation)),
          skeleton: skeleton(skl),
          name: _stem(b.animation),
          skeletonName: skl,
          names: syms,
        );
        checkGlb(c.glb);
        write('animations/$sklStem/$stem.glb', c.glb);
        write('animations/$sklStem/$stem.json', utf8.encode(json(c.sidecar)));
        return [
          'animations/$sklStem/$stem.glb',
          'animations/$sklStem/$stem.json',
        ];
      }, extra: {'skeleton': skl, 'via': via[k]});
    }

    // Audio (plan 2e): voice, the event table, the scene's banks.
    Uint8List raw(String name) =>
        input.bytesOf(name) ??
        (throw TelltaleFormatError('missing entry', source: name));
    for (final w in (g.files['wav'] ?? const <String>{}).toList()..sort()) {
      final info = <String, Object?>{};
      asset(w, 'voice', () {
        final v = convertVoice(raw(w), w);
        final rel = 'audio/voice/${safeFileName(_stem(w))}.${v.ext}';
        write(rel, v.bytes);
        info.addAll({
          'numSamples': v.numSamples,
          'rate': v.rate,
          'channels': v.channels,
          'trailingBytes': v.trailingBytes,
        });
        return [rel];
      }, extra: info);
    }
    StringTable? strings;
    final eventPaths = <String, String>{}; // hex Telltale symbol → event path
    final stringsBank = syms.nameOf(crc64OfName('Master Bank.strings.bank'));
    if (stringsBank != null) {
      asset(stringsBank, 'events', () {
        strings = FevBank.parse(raw(stringsBank)).strings;
        final table = strings!;
        for (final e in table.entries) {
          eventPaths[hex64(telltaleEventSymbol(e.guid))] = e.path;
        }
        write(
          'audio/events.json',
          utf8.encode(json({for (final e in table.entries) e.guid: e.path})),
        );
        // The Telltale side: a SoundEventName symbol is crc64("{guid}").
        write(
          'audio/event_symbols.json',
          utf8.encode(
            json({
              for (final e in table.entries)
                hex64(telltaleEventSymbol(e.guid)): e.path,
            }),
          ),
        );
        return ['audio/events.json', 'audio/event_symbols.json'];
      });
    }
    final banks = <String>{};
    void bankNames(Object? v) {
      switch (v) {
        case MetaSymbol sym:
          final n = syms.nameOf(sym.crc);
          if (n != null && n.toLowerCase().endsWith('.bank')) banks.add(n);
        case MetaObject o:
          o.fields.values.forEach(bankNames);
        case List l:
          l.forEach(bankNames);
      }
    }

    for (final a in g.agents.where((a) => a.kind == AgentKind.scene)) {
      bankNames(chain.lookup(a.localProps, 'Scene Audio Event Banks')?.value);
    }
    if (syms.nameOf(crc64OfName('Master Bank.bank')) case final String m) {
      banks.add(m);
    }
    // The bank maps: banks the game loads globally (`mbLoadAllBanksGlobally`).
    // The exe loads every `*.soundeventbankmap` of the mounted sets, not
    // only the project's: `_Project` (Master Bank, Common, …), `Menu` (Menu,
    // Menu Streaming) and the episode's own `Minecraft10<n>` (10n, 10n
    // Streaming, 10n Music). Ep105's scenes list no "Scene Audio Event
    // Banks", so the episode's banks come only from its map. The strings
    // bank is read above, not converted.
    final bankMaps =
        [
          for (final n in fileNames)
            if (n.toLowerCase().endsWith('.soundeventbankmap')) n,
        ]..sort(
          (a, b) => a.startsWith('_') == b.startsWith('_')
              ? a.toLowerCase().compareTo(b.toLowerCase())
              : (a.startsWith('_') ? -1 : 1),
        );
    for (final bankMap in bankMaps.isEmpty ? <String?>[null] : bankMaps) {
      final project = projectBanks(
        bankMap,
        () => need(bankMap!).root,
        (b) => syms.nameOf(crc64OfName(b)),
      );
      warnings.addAll(project.warnings);
      banks.addAll(project.banks.where((n) => n != stringsBank));
      if (bankMap != null) record(bankMap, 'soundeventbankmap');
    }
    for (final b in banks.toList()..sort()) {
      final info = <String, Object?>{};
      asset(b, 'bank', () {
        final dirName = 'audio/banks/${safeFileName(_stem(b))}';
        final out = convertBank(raw(b), b, strings);
        for (final (file, bytes) in out.files) {
          write('$dirName/$file', bytes);
        }
        write('$dirName/bank.json', utf8.encode(json(out.json)));
        if (out.sampleErrors > 0 ||
            out.modelError != null ||
            out.eventProblems > 0) {
          // Converted, but not completely: failures stay visible (bank.json and
          // events.json have each).
          info.addAll({
            'status': 'partial',
            if (out.sampleErrors > 0) 'sampleErrors': out.sampleErrors,
            'modelError': ?out.modelError,
            if (out.eventProblems > 0) 'eventProblems': out.eventProblems,
          });
        }
        return [
          '$dirName/bank.json',
          for (final (file, _) in out.files) '$dirName/$file',
        ];
      }, extra: info);
    }

    // Typed-JSON records of the logic files and the audio definitions.
    for (final ext in const [
      'scene',
      'prop',
      'chore',
      'dlog',
      'landb',
      'wbox',
      'ambience',
      'amap',
      'imap',
      'style',
      // Particle emitters' properties and sprites (REPORT-particles §1).
      'particle',
      'sprite',
    ]) {
      for (final n in (g.files[ext] ?? const <String>{}).toList()..sort()) {
        record(n, ext);
      }
    }

    // The shipped choice logs this episode's Lua can read
    // (slice_choice_logs.dart): typed-JSON records of each store and its
    // pages, and the merged events under `estores/` for the game.
    final epNumber = ep == null
        ? null
        : episodeNumberOf(input.root, syms.nameOf, episode!);
    for (final n
        in epNumber == null
            ? const <String>[]
            : switch (SliceSeason.of(inst.profile).choiceLogPrefix) {
                null => const <String>[],
                final prefix => generatedChoiceLogs(
                  epNumber,
                  (n) => vfs.resolve(n) == null
                      ? null
                      : syms.nameOf(crc64OfName(n)),
                  prefix: prefix,
                ),
              }) {
      record(n, 'estore');
      asset(n, 'estore', () {
        final f = need(n);
        final store = f.root as MetaObject;
        final pageNames = eventStorePages(store, syms.nameOf);
        final pages = <MetaFile>[];
        for (final p in pageNames) {
          record(p, 'epage');
          pages.add(need(p));
        }
        final rel = 'estores/${safeFileName(n)}.json';
        write(
          rel,
          utf8.encode(
            json(
              eventStoreJson(
                n,
                store,
                [for (final p in pages) p.root as MetaObject],
                CompositeSymbolNames([
                  for (final x in [f, ...pages])
                    fileSymbolNames(x, recordNames),
                ]),
              ),
            ),
          ),
        );
        return [rel];
      });
    }

    // Particle properties for the runtime (REPORT-particles §1.3): each
    // animation's name and its 1024 × 12 baked float samples (offset xyz,
    // unused, a 2×2 corner matrix, colour RGBA over normalised life).
    for (final n
        in (g.files['particle'] ?? const <String>{}).toList()..sort()) {
      asset(n, 'particle', () {
        final f = need(n);
        final root = f.root as MetaObject;
        final anims = (root['mAnimations'] as List).cast<MetaObject>();
        final samples = root.extra['samples'] as List;
        // No baked floats (Ep106's copies): the textures the exe's shader
        // samples instead.
        final fromTextures = samples.any((s) => s == null)
            ? particleSamplesFromTextures(root, f.async)
            : null;
        final rel = 'particles/${safeFileName(n)}.json';
        write(
          rel,
          utf8.encode(
            json({
              'name': root['mName'],
              'animations': [
                for (var i = 0; i < anims.length; i++)
                  {
                    'name': hex64((anims[i]['mName'] as MetaSymbol).crc),
                    'samples': switch (samples[i]) {
                      final Uint8List b => [
                        for (var k = 0; k < b.length ~/ 4; k++)
                          ByteData.sublistView(
                            b,
                          ).getFloat32(k * 4, Endian.little),
                      ],
                      _ => fromTextures?[i],
                    },
                  },
              ],
            }),
          ),
        );
        return [rel];
      });
    }

    // Flows (plan 4c): each dlog in our flow format, its Symbols named from
    // the records, the mount's Lua string constants, the performance chores'
    // file names and the dlog's own script literals.
    final dlogs = (g.files['dlog'] ?? const <String>{}).toList()..sort();
    final luaNames = MapSymbolNames(luaConstants);
    final candidateNames = <String>{};
    if (dlogs.isNotEmpty) {
      for (final n in dlogs) {
        final info = <String, Object?>{};
        asset(n, 'flow', () {
          final f = need(n);
          final root =
              (metaFileToJson(f, names: fileSymbolNames(f, recordNames))
                      as Map)['root']
                  as Map<String, Object?>;
          final mirror = jsonDecode(jsonEncode(root)) as Map<String, Object?>;
          final candidates = flowNameCandidates(mirror, allNames).toList();
          candidateNames.addAll(candidates);
          final found = MapSymbolNames(candidates);
          final doc = dlogToFlow(
            mirror,
            names: (crc) => luaNames.nameOf(crc) ?? found.nameOf(crc),
          );
          final problems = validateFlow(doc);
          final notes = flowNotes(doc);
          if (problems.isNotEmpty) {
            info['problems'] = problems;
            warnings.add('$n: ${problems.length} flow problems');
          }
          if (notes.isNotEmpty) info['notes'] = notes;
          final rel = 'flows/${safeFileName(_stem(n))}.flow.json';
          write(rel, utf8.encode(json(doc.toJson())));
          return [rel];
        }, extra: info);
      }
    }

    // Scripts (plan 4d-1): the mount's .lua as shipped bytecode (+ views)
    // with an index; the engine's Lua function names; Symbol names.
    asset('scripts', 'scripts', () {
      final r = writeSliceScripts(
        input.vfs,
        inst.cipher,
        dir,
        unluacJar: unluacJar,
      );
      warnings.addAll(r.warnings);
      return ['scripts/index.json'];
    });
    if (exeBytes != null) {
      final exe = exeBytes;
      asset(inst.profile.exeName, 'engine_api', () {
        write('engine_api.json', utf8.encode(json(engineApiNames(exe))));
        return ['engine_api.json'];
      });
    }
    // The resource sets (REPORT-boot Q2): every description, its mode,
    // priority and location, whether this boot enables it, and the scripts
    // and props it maps (ResourceSetResourceExists, ResourceLocationGetNames).
    asset('resource_sets', 'resource_sets', () {
      final on = {...?profile?.enabledSets, ?profile?.episodeSet};
      final seen = <String>{};
      write(
        'resource_sets.json',
        utf8.encode(
          json([
            for (final d in vfs.sets)
              if (seen.add(d.setName))
                {
                  'name': d.setName,
                  'priority': d.priority,
                  'mode': d.enableMode.name,
                  'location': d.logicalName,
                  'enabled':
                      d.enableMode == EnableMode.constant ||
                      (profile == null || on.contains(d.setName)),
                  'files': [
                    for (final f
                        in (setFiles[d.setName] ?? const <String>{}).toList()
                          ..sort())
                      if (f.toLowerCase().endsWith('.lua') ||
                          f.toLowerCase().endsWith('.prop'))
                        f,
                  ],
                },
          ]),
        ),
      );
      return ['resource_sets.json'];
    });
    asset('symbols', 'symbols', () {
      final crcs = <int>{};
      final re = RegExp(r'"\$(?:sym|handle)": "([0-9a-f]{16})"');
      for (final d in const ['json', 'flows']) {
        final dd = Directory('$dir/$d');
        if (!dd.existsSync()) continue;
        // In path order: a listing's order is the file system's (ext4 and
        // APFS differ), and it decided the order of symbols.json's keys.
        final files = dd.listSync(recursive: true).whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          for (final m in re.allMatches(f.readAsStringSync())) {
            crcs.add(_hexToInt(m[1]!));
          }
        }
      }
      final names = CompositeSymbolNames([
        recordNames,
        luaNames,
        MapSymbolNames(candidateNames),
      ]);
      write(
        'symbols.json',
        utf8.encode(
          json({
            for (final c in crcs)
              if (c != 0 && names.nameOf(c) != null) hex64(c): names.nameOf(c),
          }),
        ),
      );
      return ['symbols.json'];
    });

    final manifest = <String, Object?>{
      'slice': sliceName,
      'season': inst.profile.season,
      'scene': main,
      'converter': '3g-r2',
      'profile': profile?.toJson(),
      'warnings': warnings,
      'agents': [
        for (final a in g.agents)
          {
            'name': a.name,
            'kind': a.kind.name,
            'scene': ?a.scene,
            'attachAgent': a.attachAgent,
            'attachNode': hex64(a.attachNode),
            'rotation': a.rotation,
            'translation': a.translation,
            'startVisible': a.startVisible,
            'meshes': [
              for (final (m, v) in a.meshes) {'mesh': m, 'visible': v},
            ],
            'skeleton': a.skeleton,
            'meshProp': a.meshProp,
            'props': a.props,
            'parents': [
              for (final p in a.localProps.parents) input.nameOf(p) ?? hex64(p),
            ],
            'localKeys': {
              for (final g in a.localProps.groups)
                for (final (k, v) in g.entries)
                  hex64(k): {
                    'type': g.typeName,
                    'value': metaToJson(v, names: recordNames),
                  },
            },
            // Effective values (whole prop chain) where the .fscene needs
            // them; every other agent carries the props its scene sets on it
            // (the runtime reads the rest through `props`).
            'keys': {
              for (final MapEntry(key: crc, value: v)
                  in (const {
                            AgentKind.light,
                            AgentKind.camera,
                            AgentKind.scene,
                          }.contains(a.kind)
                          ? chain.flatten(a.localProps)
                          : chain.flattenLocal(a.localProps))
                      .entries)
                recordNames.nameOf(crc) ?? hex64(crc): metaToJson(
                  v.value,
                  names: recordNames,
                ),
            },
            'outputs': rigOf.containsKey(agentKey(a))
                ? {'rig': rigOf[agentKey(a)]}
                : {
                    'meshes': [
                      for (final (m, _) in a.meshes)
                        'meshes/${safeFileName(_stem(m))}.glb',
                    ],
                    // The other members of a mesh's Lua-built family (its
                    // "D3D Mesh" can be set to them at run time).
                    if (_altMeshes(a.meshes.map((m) => m.$1), meshFamilies)
                        case final alt when alt.isNotEmpty)
                      'altMeshes': [
                        for (final m in alt)
                          'meshes/${safeFileName(_stem(m))}.glb',
                      ],
                  },
          },
      ],
      'scenes': [
        for (final (sc, kind) in [
          if (ep == null)
            (main, null)
          else
            for (final s in ep.scenes) (s, '3d'),
          for (final a in addedScenes)
            if (input.vfs.resolve(a) != null)
              (
                a,
                ep == null
                    ? null
                    : a.toLowerCase().startsWith('logic')
                    ? 'logic'
                    : 'ui',
              ),
        ])
          {
            'name': sc,
            'renderPriority': () {
              for (final a in g.agents) {
                if (a.kind == AgentKind.scene &&
                    a.name.toLowerCase() == sc.toLowerCase()) {
                  return chain
                      .lookup(a.localProps, 'Scene Render Priority')
                      ?.value;
                }
              }
              return null;
            }(),
            'kind': ?kind,
            // UI scenes are drawn from their own assets too
            // (REPORT-ui-from-assets): each gets its .fscene.
            if (kind == '3d' || kind == 'ui') 'fscene': _fscenePath(sc),
          },
      ],
      'files': {
        for (final e in g.files.entries) e.key: (e.value.toList()..sort()),
        // The install's archives: files of the Archives directory location,
        // so resources to the game. Menu_Main.lua asks
        // ResourceExists("MCSM_pc_PC_DLOG_J101_data.ttarch2") on PC and
        // shows "Critical Patch Required" when it is false.
        'ttarch2': [
          for (final f
              in Directory(inst.archivesDir).existsSync()
                  ? Directory(inst.archivesDir).listSync()
                  : const <FileSystemEntity>[])
            if (f is File && f.path.toLowerCase().endsWith('.ttarch2'))
              f.uri.pathSegments.last,
        ]..sort(),
      },
      'assets': assets,
      'references': [
        for (final r in g.references)
          {
            'ref': r.ref,
            'kind': r.kind,
            'from': r.from,
            if (eventPaths[r.ref] case final String path) 'event': path,
          },
      ],
      'unresolved': [
        for (final u in g.unresolved)
          {'ref': u.ref, 'kind': u.kind, 'from': u.from, 'reason': u.reason},
      ],
      // Files from the main menu's boot ([MenuFiles]): the game loads each
      // only while its set is enabled.
      if (menu != null)
        'setFiles': () {
          final walked = {
            for (final fs in g.files.values)
              for (final f in fs) f.toLowerCase(),
          };
          final held = {
            for (final MapEntry(:key, :value) in menu.sets.entries)
              if (walked.contains(key.toLowerCase())) key: value,
          };
          return {
            for (final set in {...held.values}.toList()..sort())
              set: [
                for (final MapEntry(:key, :value) in held.entries)
                  if (value == set) key,
              ]..sort(),
          };
        }(),
    };

    // The .fscene (plan 2d-2), built from the manifest exactly as a reader would see it:
    // rig node indices from the rigs written above, joint indices from the skeletons.
    final rigNodes = <String, Map<String, int>>{
      for (final a in assets)
        if (a['kind'] == 'rig' && a['status'] == 'converted')
          for (final o in (a['outputs'] as List).cast<String>())
            o: {
              for (final (i, n)
                  in (readGlb(File('$dir/$o').readAsBytesSync()).json['nodes']
                          as List)
                      .cast<Map>()
                      .indexed)
                if (n['name'] case final String name) name: i,
            },
    };
    final skeletonJoints = {
      for (final MapEntry(key: k, value: s) in skeletons.entries)
        k: {for (final (i, j) in s.joints.indexed) j.name: i},
    };
    // One per 3D scene of an episode, each from its own agents.
    final decoded = jsonDecode(json(manifest)) as Map<String, Object?>;
    for (final sc in [
      ...?ep?.scenes,
      if (ep == null) main,
      if (ep != null)
        for (final a in addedScenes)
          if (input.vfs.resolve(a) != null &&
              !a.toLowerCase().startsWith('logic'))
            a,
    ]) {
      asset(sc, 'scene', () {
        final doc = buildSliceScene(
          decoded,
          scene: sc,
          rigNodes: rigNodes,
          skeletonJoints: skeletonJoints,
        );
        final rel = _fscenePath(sc);
        write(rel, utf8.encode(writeFscene(doc)));
        return [rel];
      });
    }

    final failed = assets.where((a) => a['status'] != 'converted').length;
    write('manifest.json', utf8.encode(json(manifest)));
    // The clip census: what the game can play that the slice lacks.
    final audit = sliceClipAudit(
      gaps: g.gaps,
      assets: assets,
      exists: (rel) => File('$dir/$rel').existsSync(),
    );
    write('audit.json', utf8.encode(json(audit)));
    return SliceResult(
      dir,
      assets.length - failed,
      failed,
      g.unresolved.length,
      clipGaps: audit['count'] as int,
    );
  } finally {
    vfs.close();
    menu?.vfs.close();
  }
}

String _fscenePath(String scene) =>
    'scenes/${safeFileName(_stem(scene))}.fscene';

int _hexToInt(String h) =>
    (int.parse(h.substring(0, 8), radix: 16) << 32) |
    int.parse(h.substring(8), radix: 16);

/// The share of [skl]'s joints [anm] moves: a skeletal pose's bones (0 pads
/// the bone lists) and keyed transforms named like a joint, matched by name
/// as the exe binds an animation to an agent's skeleton at play time.
double _animCover(VfsSliceInput input, String anm, String skl) {
  try {
    final a = input.file(anm), k = input.file(skl);
    if (a == null || k == null) return 0;
    final anim = AnimationS1.fromMeta(a);
    final sk = SkeletonInfo.fromMeta(k);
    if (sk.joints.isEmpty) return 0;
    final moved = <int>{};
    for (final v in anim.values) {
      for (final b in v.skeletal?.bones ?? const <int>[]) {
        if (b != 0 && sk.indexOf(b) != null) moved.add(b);
      }
      if (v.transformKeys != null && sk.indexOf(v.name) != null) {
        moved.add(v.name);
      }
    }
    return moved.length / sk.joints.length;
  } on TelltaleFormatError {
    return 0;
  }
}
