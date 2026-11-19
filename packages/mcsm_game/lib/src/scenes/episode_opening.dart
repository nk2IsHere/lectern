// The scene an episode's new game shows first, for the player's loads ahead
// while a menu shows: the episode's first script (`Episode - First
// Script`), its scene (`Script to Scene Map`), and the scene that scene's
// SceneLoader shows first (the first head node of its dialogs' `Cutscenes`
// folder naming a scene by its `Preload - Scene for Node Chain`:
// SceneLoader_Init).
import 'package:mcsm_chore/mcsm_chore.dart';

import '../lua/objects.dart' show hex64, symbolOfLua;
import 'dialogs.dart';

/// The 3D scenes a new game of [slice]'s episode shows first, in order
/// ([firstScript]: the episode set's `Episode - First Script`), and the
/// locations of `logic_game_locations.prop` (lower-case), whose absence
/// from the open scenes says a menu shows.
({List<String> opening, Set<String> locations}) episodeOpening(
  SliceIndex slice,
  DialogLibrary dialogs,
  String? firstScript,
) {
  final locations = slice.prop('logic_game_locations.prop');
  List<List> entries(String key) =>
      switch (locations?[hex64(symbolOfLua(key))]) {
        {r'$map': final List m} => [...m.whereType<List>()],
        _ => const [],
      };
  final byScript = {
    for (final e in entries('Script to Scene Map'))
      if (e.length == 2 && e[0] is String && e[1] is String)
        (e[0] as String).toLowerCase(): e[1] as String,
  };
  final dialogScenes = entries('Dialog to Scene Map');
  final places = {
    for (final e in dialogScenes)
      if (e.length == 2) '${e[1]}'.toLowerCase(),
  };
  final out = <String>[];
  final stem = firstScript?.toLowerCase().replaceFirst(RegExp(r'\.lua$'), '');
  final first = stem == null ? null : byScript[stem];
  if (first != null) {
    out.add(first);
    for (final e in dialogScenes) {
      if (e.length != 2 || '${e[1]}'.toLowerCase() != first.toLowerCase()) {
        continue;
      }
      final doc = dialogs.byName('${e[0]}');
      if (doc == null) continue;
      for (final f in doc.folders) {
        if (f.name.crc != _cutscenes) continue;
        // The first head node naming a scene (the recap's own chain, its
        // first, names none).
        for (final c in f.children) {
          final chain = doc.node(c.link.id)?.props.user?[_chainScene]?.value;
          if (chain is! String || chain.isEmpty) continue;
          out.add(
            chain.toLowerCase().endsWith('.scene') ? chain : '$chain.scene',
          );
          break;
        }
      }
    }
  }
  return (opening: out, locations: places);
}

final _cutscenes = symbolOfLua('Cutscenes');
final _chainScene = symbolOfLua('Preload - Scene for Node Chain');
