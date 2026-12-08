import 'dart:io';

import 'package:telltale/telltale.dart';

import '../mcsm_paths.dart' show gameDir, sliceSeasonName;
import 'declarations.dart';

// alloc-cold: once per isolate.
/// The declarations of the base and of the mods of the game folder, read
/// once in each isolate. Throws a [DeclarationError] when they cannot be
/// read.
Declarations gameDeclarations() => _declarations ??= Declarations.read(
  game: Directory(gameDir()).existsSync() ? gameDir() : null,
);
Declarations? _declarations;

/// Uses [d] in place of [gameDeclarations] in this isolate, such as the
/// declarations of a test's own mods. Null reads them again.
void useDeclarations(Declarations? d) {
  _declarations = d;
  _profiles = null;
}

/// The profiles of the declared seasons in their order.
List<GameProfile> gameProfiles() =>
    _profiles ??= profilesOf(gameDeclarations());
List<GameProfile>? _profiles;

/// The profiles of the seasons of [d] in their order.
List<GameProfile> profilesOf(Declarations d) => [
  for (final s in d.seasons)
    GameProfile.fromRecord(
      s.record,
      builds: [for (final b in d.buildsOf(s.id)) b.record],
    ),
];

/// The profile of the declared season [id]. Throws an [ArgumentError] that
/// gives the known ones otherwise.
GameProfile gameProfile(String id) => GameProfile.among(gameProfiles(), id);

/// Opens the install [dir] of the declared season [season], or of the
/// declared season whose exe is there.
GameInstall openGameInstall(String dir, {String? season}) =>
    openInstallOf(dir, season == null ? null : gameProfile(season));

/// Opens the install [dir] as [season], or as the declared season whose exe
/// is there when [season] is null.
GameInstall openInstallOf(String dir, GameProfile? season) => GameInstall.open(
  dir,
  season: season,
  seasons: season == null ? gameProfiles() : const [],
);

/// The traced exe that the season of [slice] runs on, from the season of its
/// manifest.
TracedExe sliceEngine(String slice) =>
    gameProfile(sliceSeasonName(slice)).engine;
