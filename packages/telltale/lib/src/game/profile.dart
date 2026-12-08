import 'dart:typed_data';

import '../crypto/blowfish.dart';

/// A shipped exe whose formats and rules the readers are traced on. A
/// season declares the one its game runs on.
enum TracedExe {
  gameApp('GameApp.exe'),
  minecraft2('Minecraft2.exe');

  const TracedExe(this.file);

  /// The exe's file name, as a season's `engine` gives it.
  final String file;

  /// The traced exe of the file name [file]. Throws an [ArgumentError] that
  /// gives the known ones otherwise.
  static TracedExe of(String file) {
    for (final e in values) {
      if (e.file.toLowerCase() == file.toLowerCase()) return e;
    }
    throw ArgumentError.value(
      file,
      'engine',
      'not a traced exe (known: ${[for (final e in values) e.file].join(', ')})',
    );
  }
}

/// The facts of a season's install that the readers need: its id, its
/// names, its exe and archives, the traced exe it runs on, the traced builds
/// and the archives' key (formats/telltale/archives.md). The season's record
/// in `seasons.yml` gives them ([GameProfile.fromRecord]).
class GameProfile {
  const GameProfile({
    required this.season,
    required this.label,
    required this.title,
    required this.exeName,
    required this.archivePrefix,
    this.macApp,
    required this.engine,
    required this.builds,
    required String keyHex,
  }) : _keyHex = keyHex;

  /// Builds the profile from the season's record [season] and the records
  /// of its traced builds [builds], with the field names of `seasons.yml`
  /// and `builds.yml`. Throws an [ArgumentError] for an unknown `engine`.
  factory GameProfile.fromRecord(
    Map<String, Object?> season, {
    Iterable<Map<String, Object?>> builds = const [],
  }) => GameProfile(
    season: season['id']! as String,
    label: season['label']! as String,
    title: season['title']! as String,
    exeName: season['exe']! as String,
    archivePrefix: season['archives']! as String,
    macApp: season['mac_app'] as String?,
    engine: TracedExe.of(season['engine']! as String),
    builds: [
      for (final b in builds)
        TracedBuild(
          store: b['store']! as String,
          sha256: b['sha256']! as String,
          version: b['version']! as String,
        ),
    ],
    keyHex: season['key']! as String,
  );

  /// The season's id, such as `s1`: its overlay, install folder and the
  /// manifests' `season`.
  final String season;

  /// The season's name in the menus and the game's title.
  final String label, title;
  final String exeName;

  /// The start of the season's archive names.
  final String archivePrefix;

  /// The start of the Mac version's bundle name, null where the season has
  /// no Mac version.
  final String? macApp;
  final TracedExe engine;

  /// The builds of the exe that the slicer is traced on.
  final List<TracedBuild> builds;
  final String _keyHex;

  /// Whether the exe holds the direction bases of the Enlighten solvers.
  bool get enlighten => engine == TracedExe.minecraft2;

  Uint8List get key => Uint8List.fromList([
    for (var i = 0; i < _keyHex.length; i += 2)
      int.parse(_keyHex.substring(i, i + 2), radix: 16),
  ]);

  Blowfish newCipher() => Blowfish(key, telltale: true);

  /// The profile of [seasons] whose [season] is [id] in any case. Throws an
  /// [ArgumentError] that gives the known ones otherwise.
  static GameProfile among(List<GameProfile> seasons, String id) {
    for (final p in seasons) {
      if (p.season == id.toLowerCase()) return p;
    }
    throw ArgumentError.value(
      id,
      'season',
      'unknown season (known: ${seasons.map((p) => p.season).join(', ')})',
    );
  }
}

/// A build of a season's exe that the slicer is traced on [LOCAL]: the store
/// that sold it, the SHA-256 of the exe and the file version in its
/// resources.
class TracedBuild {
  const TracedBuild({
    required this.store,
    required this.sha256,
    required this.version,
  });

  final String store;

  /// The exe's SHA-256 in lower-case hex.
  final String sha256;
  final String version;
}
