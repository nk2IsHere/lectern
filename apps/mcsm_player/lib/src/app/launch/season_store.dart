// The user store a slice's game keeps. Each season's exe has its own user
// directory (its prefs, with the DLC list Menu_Episodes.lua makes a tile of
// each entry from, its save slots and event logs), so the default store is
// per season: S1's `saves/default`, S2's `saves/s2`. One shared store gave
// S2's episode select S1's Episode6–8 prefs as three tiles more, which show
// "." for a title (UI_CarouselElementEpisode.lua: an episode past
// ui_episode_info.prop's Episode Count), and both seasons wrote the same
// save slot names. A --saves directory is used as given.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The store [slice]'s game reads and writes, for the player's [saves]
/// (null: none). The default store of a season other than S1 is its own
/// directory beside it, first made from the default store when that one
/// holds the season's save slots ([seedSeasonStore]).
String? seasonStore(String? saves, String slice) {
  final shared = mcsmPath('saves/default');
  if (saves == null || saves != shared) return saves;
  final season = sliceSeasonName(slice);
  if (season == 's1') return saves;
  final own = mcsmPath('saves/$season');
  seedSeasonStore(
    own,
    from: shared,
    episodeSetPrefix: 'Minecraft${season[1]}0',
  );
  return own;
}

/// The slice manifest's `season` (`s1` when it names none), read from the
/// manifest's head (it is first among the manifest's keys after the name;
/// the whole file is megabytes).
String sliceSeasonName(String slice) {
  final f = File('$slice/manifest.json');
  if (!f.existsSync()) return 's1';
  final raf = f.openSync();
  try {
    final head = utf8.decode(raf.readSync(4096), allowMalformed: true);
    return RegExp(r'"season"\s*:\s*"([a-z0-9]+)"').firstMatch(head)?[1] ?? 's1';
  } finally {
    raf.closeSync();
  }
}

/// Makes the season's store [dir] from the shared store [from] once, when
/// [dir] does not exist and [from]'s autosave names one of the season's
/// episode sets ([episodeSetPrefix]): the save slots and event logs played
/// before the stores were split go on in the season's own store. Its prefs
/// come along without their DLC map, which held the other season's
/// entries; the season's DLCStatus.lua makes its own again at the boot.
void seedSeasonStore(
  String dir, {
  required String from,
  required String episodeSetPrefix,
}) {
  if (Directory(dir).existsSync()) return;
  final autosave = File('$from/bundles/_saveslot1_autosave.bundle.json');
  if (!autosave.existsSync() ||
      !autosave.readAsStringSync().contains(episodeSetPrefix)) {
    return;
  }
  for (final sub in ['bundles', 'estores']) {
    final src = Directory('$from/$sub');
    if (!src.existsSync()) continue;
    Directory('$dir/$sub').createSync(recursive: true);
    for (final f in src.listSync().whereType<File>()) {
      f.copySync('$dir/$sub/${f.uri.pathSegments.last}');
    }
  }
  final index = File('$from/store.json');
  if (index.existsSync()) index.copySync('$dir/store.json');
  final props = Directory('$from/props');
  if (!props.existsSync()) return;
  Directory('$dir/props').createSync(recursive: true);
  final dlc = hex64(symbolOfLua('DLC'));
  for (final f in props.listSync().whereType<File>()) {
    final to = '$dir/props/${f.uri.pathSegments.last}';
    final j = jsonDecode(f.readAsStringSync());
    if (j is Map && j['name'] == 'prefs.prop' && j['set'] is Map) {
      final list = (j['set'] as Map)['props'];
      if (list is List) {
        list.removeWhere(
          (p) => p is Map && (p['key'] as Map?)?[r'$sym'] == dlc,
        );
      }
      File(to).writeAsStringSync(jsonEncode(j));
    } else {
      f.copySync(to);
    }
  }
}
