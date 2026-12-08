part of 'slice_job.dart';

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
/// Every episode's slice also holds the main menu the episode ends in, whose
/// `SubProject_Switch` enables the Menu project's sets ({Minecraft101, UI}):
/// the key art names files only Minecraft101 holds, the TownFair crowd's
/// idle chores, which the exe plays at the menu [ORACLE menu key art]. These
/// are the files of the menu scenes' closure in the Menu boot that this boot
/// can't resolve, each with the set the game needs enabled to load it
/// ([sets]: the set its archive belongs to, or for a patch set the set
/// owning its destination; see formats/telltale/resdesc.md "Episode boot").
class MenuFiles {
  MenuFiles(this.vfs, this.names, this.sets, this.enabledSets);
  final GameVfs vfs;
  final SymbolNames names;

  /// The sets that the Menu project's boot enables, which [vfs] mounts.
  final Set<String> enabledSets;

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
    this.archive,
  });
  final String dir;
  final int converted, failed, unresolved;

  /// The slice's archive, which the caller finishes after the steps that
  /// write its loose files (the shader bundles), or null for a folder.
  final OverlayWriter? archive;

  /// `audit.json`'s count: clips the game can play that the slice lacks.
  final int clipGaps;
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
  Set<String> options,
  SymbolNames episodeNames,
  String language,
) {
  final EpisodeProfile menu;
  try {
    menu = episodeProfile(
      inst,
      'Menu',
      options: options,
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
  final g =
      SliceWalk(
        VfsSliceInput(vfs, names, registry: MetaTypeRegistry.of(inst.profile)),
        language: language,
      ).walk(
        scenes.first,
        addedScenes: scenes.skip(1).toList(),
        // What the menu's Lua names by concatenation (SliceSeason.extraRoots).
        extraRoots: [
          for (final n in SliceSeason.of(inst.profile).extraRoots())
            if (vfs.resolve(n) != null) n,
        ],
      );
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
  return MenuFiles(vfs, names, sets, menu.enabledSets);
}
