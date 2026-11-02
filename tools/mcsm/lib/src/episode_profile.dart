import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import 'slice_season.dart';

/// Jesse's voice, chosen at character select (PlayerChoice.lua): choices 1–3 are
/// female (the base data), 4–6 male (sticky localization sets over the episode).
enum JesseVoice { male, female }

/// The resource sets the game enables when it boots one episode
/// (docs/formats/lua-and-resdesc.md "Episode boot"). Constant sets are always on.
class EpisodeProfile {
  EpisodeProfile(this.episodeSet, this.jesse, this.enabledSets);
  final String episodeSet;
  final JesseVoice jesse;

  /// The non-constant sets that are on.
  final Set<String> enabledSets;

  /// This episode's view of the install: no other episode, no unregistered archive.
  GameVfs mount(GameInstall install) => GameVfs.mount(
    install,
    enabledSets: enabledSets,
    tolerant: true,
    includeUnregistered: false,
  );

  Map<String, Object?> toJson() => {
    'episodeSet': episodeSet,
    'jesse': jesse.name,
    'enabledSets': [...enabledSets]..sort(),
  };
}

/// [episodeSet]'s config prop (`<set>.prop`) and its prop chain, read from a mount
/// of the constant sets plus that set. SubProject.lua refuses to boot a set without
/// one, so a missing prop is a [UsageException].
({MetaPropertySet config, PropChain chain, Set<String> sets}) _config(
  GameInstall install,
  String episodeSet,
  MetaTypeRegistry registry,
) {
  final vfs = GameVfs.mount(
    install,
    enabledSets: {episodeSet},
    tolerant: true,
    includeUnregistered: false,
  );
  try {
    final sets = {for (final s in vfs.sets) s.setName};
    if (!sets.contains(episodeSet)) {
      throw UsageException(
        'episode set "$episodeSet" is not a registered resource set',
        '',
      );
    }
    MetaPropertySet? load(FileCopy? c) {
      if (c == null) return null;
      final root = MetaFile.parse(c.open(), registry).root;
      return root is MetaPropertySet ? root : null;
    }

    final config =
        load(vfs.resolve('$episodeSet.prop')) ??
        (throw UsageException(
          '$episodeSet.prop does not exist: the game cannot boot $episodeSet',
          '',
        ));
    final byCrc = {
      for (final cs in vfs.allCopies()) cs.first.entry.nameCrc: cs.first,
    };
    // Parents are parsed now; the mount closes when this returns.
    final cache = <int, MetaPropertySet?>{};
    final chain = PropChain(
      (crc) => cache.putIfAbsent(crc, () => load(byCrc[crc])),
    );
    for (final p in chain.parentsInOrder(config)) {
      chain.load(p);
    }
    return (config: config, chain: chain, sets: sets);
  } finally {
    vfs.close();
  }
}

/// The episode number PlayerChoice.lua uses for the Jesse voice sets: the config
/// prop's `Episode - Number`, else the digits ending the set name.
int? episodeNumber(
  GameInstall install,
  String episodeSet, {
  required MetaTypeRegistry registry,
}) {
  final c = _config(install, episodeSet, registry);
  return _number(c.chain, c.config, episodeSet);
}

int? _number(PropChain chain, MetaPropertySet config, String episodeSet) {
  final v = chain.lookup(config, 'Episode - Number')?.value;
  if (v is int && v > 0) return v;
  final m = RegExp(r'(\d+)$').firstMatch(episodeSet);
  return m == null ? null : int.parse(m.group(1)!);
}

/// What SubProject.lua and PlayerChoice.lua enable for [episodeSet]:
/// - the episode set;
/// - its config prop's `SubProject - Resource Sets`, through the prop chain;
/// - for male Jesse, the season's voice sets ([SliceSeason.jesseMaleSets];
///   S1: `JesseMale`, `JesseMale<n>` and `JesseMaleChores<n>`, where `<n>` is
///   the config prop's `Episode - Number`).
///
/// Sets are named by `setName`: enabling one also applies the patch descriptions
/// that join it (docs/formats/lua-and-resdesc.md "Episode boot"). Every name must
/// be a registered set; otherwise a [UsageException] names it.
EpisodeProfile episodeProfile(
  GameInstall install,
  String episodeSet, {
  required JesseVoice jesse,
  required MetaTypeRegistry registry,
}) {
  final c = _config(install, episodeSet, registry);
  void known(String name, String what) {
    if (!c.sets.contains(name)) {
      throw UsageException(
        '$what "$name" is not a registered resource set',
        '',
      );
    }
  }

  final out = {episodeSet};
  final value = c.chain.lookup(c.config, 'SubProject - Resource Sets')?.value;
  if (value != null && value is! List) {
    throw UsageException(
      '$episodeSet.prop: "SubProject - Resource Sets" is not a list',
      '',
    );
  }
  for (final n in (value as List?) ?? const []) {
    if (n is! String) {
      throw UsageException(
        '$episodeSet.prop: "SubProject - Resource Sets" holds a non-string',
        '',
      );
    }
    known(n, 'config resource set');
    out.add(n);
  }
  if (jesse == JesseVoice.male) {
    final n = _number(c.chain, c.config, episodeSet);
    for (final s in SliceSeason.of(install.profile).jesseMaleSets(n)) {
      known(s, 'Jesse voice set');
      out.add(s);
    }
  }
  return EpisodeProfile(episodeSet, jesse, out);
}

/// The episode [sceneFile] belongs to: the unique bootable set whose name ends in
/// digits (an episode) and holds a copy of it. Null when no episode holds it (menu
/// scenes); several is a [UsageException] naming them.
String? inferEpisodeSet(GameInstall install, String sceneFile) {
  final vfs = GameVfs.mount(install, tolerant: true);
  try {
    final sets = <String>{
      for (final c in vfs.copies(sceneFile))
        if (c.mount.set case final s?
            when s.enableMode == EnableMode.bootable &&
                RegExp(r'\d+$').hasMatch(s.name))
          s.name,
    };
    if (sets.length > 1) {
      throw UsageException(
        '$sceneFile is in ${(sets.toList()..sort()).join(', ')}; pass --episode',
        '',
      );
    }
    return sets.isEmpty ? null : sets.single;
  } finally {
    vfs.close();
  }
}
