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

import 'package:mcsm_game/mcsm_game.dart' show GameSeason, hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The store [slice]'s game reads and writes, for the player's [saves]
/// (null: none). The default store of a season without the shared store
/// ([GameSeason.sharedStore]) is its own directory beside it, first made from the default store when that one
/// holds the season's save slots ([seedSeasonStore]).
String? seasonStore(String? saves, String slice) {
  final season = sliceSeasonName(slice);
  final own = seasonStoreOf(saves, season);
  if (own == null || own == saves) return own;
  seedSeasonStore(
    own,
    from: saves!,
    episodeSets: [
      for (final e in gameDeclarations().episodesOf(season)) ?e.episode,
    ],
  );
  return own;
}

/// The store of [season], such as `s2`, for the player's [saves], whether
/// or not it exists yet. Null [saves] give none.
String? seasonStoreOf(String? saves, String season) {
  if (saves == null || saves != mcsmPath('saves/default')) return saves;
  if (GameSeason.byName(season).sharedStore) return saves;
  return mcsmPath('saves/$season');
}

/// Makes the season's store [dir] from the shared store [from] once, when
/// [dir] does not exist and [from]'s autosave names one of the season's
/// episode sets ([episodeSets]): the save slots and event logs played
/// before the stores were split go on in the season's own store. Its prefs
/// come along without their DLC map, which held the other season's
/// entries; the season's DLCStatus.lua makes its own again at the boot.
void seedSeasonStore(
  String dir, {
  required String from,
  required List<String> episodeSets,
}) {
  if (Directory(dir).existsSync()) return;
  final autosave = File('$from/bundles/_saveslot1_autosave.bundle.json');
  if (!autosave.existsSync()) return;
  final text = autosave.readAsStringSync();
  if (!episodeSets.any(text.contains)) return;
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
