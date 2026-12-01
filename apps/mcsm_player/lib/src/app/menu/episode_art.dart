// The episode art that apps/mcsm_player/tool/episode_art makes for the
// episodes without pictures of their own, from their season's episode menu
// scene. It is in the game folder's `episode_art/textures/`, a page picture
// and a card per episode overlay.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_catalog.dart';

/// The episode art's folder, which the menu's kit reads textures from after
/// the seasons' own.
String episodeArtDir() => '${gameDir()}/episode_art';

final _made = <String, bool>{};

/// The page picture of the episode overlay [e], or null when the tool has
/// not made one.
String? madeArt(CatalogEntry e) => _has('episode_art_${e.name}');

/// The card picture of [e], or null when the tool has not made one.
String? madeCard(CatalogEntry e) => _has('episode_art_${e.name}_card');

// alloc-cold: once per picture, the menu's pages ask again from the map.
String? _has(String stem) =>
    (_made[stem] ??= File('${episodeArtDir()}/textures/$stem.png').existsSync())
    ? stem
    : null;

/// The made pictures of the catalog's episodes, for the kit to load ahead.
List<String> madeArtOf(Map<int, List<CatalogEntry>> catalog) => [
  for (final list in catalog.values)
    for (final e in list)
      if (e.isEpisode) ...[?madeArt(e), ?madeCard(e)],
];
