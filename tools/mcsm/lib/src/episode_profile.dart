import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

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

/// What SubProject.lua and PlayerChoice.lua enable for [episodeSet]:
/// - the episode set;
/// - its config prop's `SubProject - Resource Sets`, through the prop chain;
/// - for male Jesse, `JesseMale`, `JesseMale<n>` and `JesseMaleChores<n>`, where
///   `<n>` is the episode number ending the set name.
///
/// Every name must be a registered set; otherwise a [UsageException] names it.
EpisodeProfile episodeProfile(
  GameInstall install,
  String episodeSet, {
  required JesseVoice jesse,
  required MetaTypeRegistry registry,
}) {
  final vfs = GameVfs.mount(
    install,
    enabledSets: {episodeSet},
    tolerant: true,
    includeUnregistered: false,
  );
  try {
    final names = {for (final s in vfs.sets) s.name};
    void known(String name, String what) {
      if (!names.contains(name)) {
        throw UsageException(
          '$what "$name" is not a registered resource set',
          '',
        );
      }
    }

    known(episodeSet, 'episode set');
    final out = {episodeSet};
    MetaPropertySet? load(FileCopy? c) {
      if (c == null) return null;
      final root = MetaFile.parse(c.open(), registry).root;
      return root is MetaPropertySet ? root : null;
    }

    final config = load(vfs.resolve('$episodeSet.prop'));
    if (config != null) {
      final byCrc = {
        for (final cs in vfs.allCopies()) cs.first.entry.nameCrc: cs.first,
      };
      final chain = PropChain((crc) => load(byCrc[crc]));
      final value = chain.lookup(config, 'SubProject - Resource Sets')?.value;
      for (final n
          in value is List ? value.whereType<String>() : const <String>[]) {
        known(n, 'config resource set');
        out.add(n);
      }
    }
    if (jesse == JesseVoice.male) {
      final n = RegExp(r'(\d+)$').firstMatch(episodeSet)?.group(1);
      for (final s in [
        'JesseMale',
        if (n != null) ...['JesseMale$n', 'JesseMaleChores$n'],
      ]) {
        known(s, 'Jesse voice set');
        out.add(s);
      }
    }
    return EpisodeProfile(episodeSet, jesse, out);
  } finally {
    vfs.close();
  }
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
