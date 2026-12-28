// The main menu's lists for the mods' player scripts.
import '../mods/scripts/player_scripts.dart' show PlayerScripts;
import '../mods/scripts/script_library.dart';
import 'copied_start.dart';
import 'episode_pages.dart' show episodeTitles;
import 'game_menu.dart';

/// Gives the player scripts the episodes, playthroughs and choices of [m] as
/// it has read them, and its way to start an episode.
void tellLibrary(GameMenuState m) {
  final scripts = PlayerScripts.shared;
  if (scripts == null) return;
  final library = scripts.library;
  final episodes = <LibraryEpisode>[
    for (final season in m.widget.catalog.keys.toList()..sort())
      for (final e in m.widget.catalog[season]!)
        if (e.isEpisode)
          (
            entry: e,
            title: ScriptLibrary.plain(
              episodeTitles(m, e).$2,
            ).replaceAll(RegExp('[“”"]'), ''),
          ),
  ];
  library.onStart = copiedStart(
    m.widget.onStart,
    log: library.log,
    copied: (s, copy) =>
        scripts.copied({'episode': ScriptLibrary.idOf(s.entry), ...copy}),
  );
  library.take(episodes, {
    for (final MapEntry(key: season, value: data) in m.seasons.entries)
      season: (
        data: data,
        marks: m.marks[season],
        store: m.widget.stores[season],
      ),
  });
}
