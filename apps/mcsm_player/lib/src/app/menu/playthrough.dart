// A playthrough across the seasons. Season One's last episode, finished in
// a run the menu started, leads into Season Two's first with that
// playthrough's choices, as S2's save file creator imports an S1 save
// [SRC Menu_SaveFileCreator.lua, SaveFileImporter.lua of S2].
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show InputReplay;

import '../launch/season_store.dart';
import '../setup/setup_look.dart' show setupMenuDir;
import 'game_catalog.dart';
import 'game_menu.dart';
import 'jesse_choice.dart';
import 'menu_service.dart';

/// Each season's user store for the menu, from the run's saves folder, of
/// the seasons of [c] and of [early], whose menu's files in [menu] stand in
/// for their first episode.
Map<int, String?> menuStores(
  String? saves,
  Map<int, List<CatalogEntry>> c, {
  Set<int> early = const {},
  String? menu,
}) => {
  for (final season in early)
    season: seasonStore(saves, setupMenuDir(season, menu)),
  for (final MapEntry(key: season, value: list) in c.entries)
    if (list.firstOrNull case final first?)
      season: seasonStore(saves, first.path),
};

/// The start of S2's first episode after [ended], a run of [catalog]'s
/// last S1 episode in save slot [slot], when that slot's event log holds
/// the episode's end, else null. The S2 game is a new playthrough in its
/// next free save slot that imports the S1 slot's choices and takes its
/// Jesse.
Future<MenuStart?> nextSeasonStart(
  Map<int, List<CatalogEntry>> catalog,
  Map<int, String?> stores,
  CatalogEntry ended,
  String slot,
) async {
  final last = catalog[1]?.where((e) => e.isEpisode).lastOrNull;
  final first = catalog[2]?.where((e) => e.isEpisode).firstOrNull;
  final s1 = stores[1];
  if (last == null || first == null || s1 == null) return null;
  if (ended.name != last.name) return null;
  final read = await readMenuSeason(last.path, s1, const []);
  if (!(read.finished[slot]?.contains(last.number) ?? false)) return null;
  final jesse = read.jesse[slot] == null
      ? null
      : carriedJesse(read.jesse[slot]!, from: 1, to: 2);
  return (
    entry: jesse == null ? first : first.withJesse(jesseVoice(2, jesse)),
    start: {
      'kind': 'episode',
      'slot': nextFreeSlot(stores[2]),
      'choices': 'import:${RegExp(r'\d+').firstMatch(slot)?[0] ?? 1}:$s1',
      'jesse': ?jesse,
    },
  );
}

/// The save slot of the test run, in which the look editor starts scenes. It
/// is the same slot for each start. The numbers of the playthroughs begin at 1.
const testRunSlot = 'saveslot0.bundle';

/// The menu's run of the episode [slice] in [catalog] with the recorded start
/// [start], or null for an episode that the catalog lacks.
MenuStart? menuRunOf(
  Map<int, List<CatalogEntry>> catalog,
  String slice,
  Map<String, Object?> start,
) {
  final entry = [
    for (final l in catalog.values) ...l,
  ].where((e) => e.plays(slice)).firstOrNull;
  if (entry == null) return null;
  return (entry: entry.withJesse(jesseOf(catalog, slice)), start: start);
}

/// The menu's run [run] after a new session of it that [start] begins, or null
/// for a session along the recording [replay]. The run goes on in the session's
/// save slot, so the next episode starts there with its choices.
MenuStart? menuRunIn(
  MenuStart? run,
  Map<String, Object?>? start, [
  InputReplay? replay,
]) => switch ((start ?? replay?.start)?['slot']) {
  final String slot when run != null => (
    entry: run.entry,
    start: {...run.start, 'slot': slot},
  ),
  _ => run,
};

/// The first save slot `saveslot<n>.bundle` of [store] that holds no saves.
String nextFreeSlot(String? store) {
  var top = 0;
  final dir = Directory('${store ?? ''}/bundles');
  if (store != null && dir.existsSync()) {
    for (final f in dir.listSync()) {
      final m = RegExp(r'^_saveslot(\d+)_').firstMatch(f.uri.pathSegments.last);
      if (m != null && int.parse(m[1]!) > top) top = int.parse(m[1]!);
    }
  }
  return 'saveslot${top + 1}.bundle';
}
