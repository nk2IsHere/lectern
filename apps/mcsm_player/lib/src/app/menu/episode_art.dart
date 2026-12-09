// The episode art that apps/mcsm_player/tool/episode_art makes for the
// episodes without pictures of their own, from their season's episode menu
// scene. It is in the UI mod's folder of a season whose look takes made
// cards, such as `mods/ui/s1/textures/`, a page picture and a card per
// episode by its slice's name, read through the season's overlay as any texture's
// picture is (sliceTextureFile).

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_catalog.dart';
import 'menu_kit.dart' show menuMods, seasonDir;
import 'menu_look.dart';

final _made = <String, bool>{};

/// The page picture of the episode overlay [e], or null when the tool has
/// not made one.
String? madeArt(CatalogEntry e) => _has('episode_art_${_episode(e.name)}');

/// The card picture of [e], or null when the tool has not made one.
String? madeCard(CatalogEntry e) =>
    _has('episode_art_${_episode(e.name)}_card');

/// The slice of the episode overlay [name], such as `ep101` for its layer
/// `ep101_male`, or [name] for an overlay that no declaration gives.
String _episode(String name) =>
    gameDeclarations().overlayOf(name)?.slice.name ?? name;

// alloc-cold: once per picture, the menu's pages ask again from the map.
String? _has(String stem, {String? game, String? own}) =>
    (_made[stem] ??=
        MenuLook.values.any(
          (l) =>
              !l.displayCards &&
              sliceTextureFile(seasonDir(l.number, game), stem) != null,
        ) ||
        menuMods(
          game: game,
          own: own,
        ).any((m) => overlayTextureFile(m, stem) != null))
    ? stem
    : null;

/// The made pictures of the catalog's episodes and of the [pending]
/// overlays of a conversion, for the kit to load ahead, of the game folder
/// [game] and the player's own UI mod [own] as [menuMods] takes them.
List<String> madeArtOf(
  Map<int, List<CatalogEntry>> catalog, {
  String? game,
  String? own,
  List<String> pending = const [],
}) => [
  for (final name in {
    for (final list in catalog.values)
      for (final e in list)
        if (e.isEpisode) _episode(e.name),
    for (final p in pending) _episode(p),
  }) ...[
    ?_has('episode_art_$name', game: game, own: own),
    ?_has('episode_art_${name}_card', game: game, own: own),
  ],
];
