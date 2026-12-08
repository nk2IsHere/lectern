import 'dart:io';

import 'package:yaml/yaml.dart';

import '../game/profile.dart';

/// The profiles of the base game's seasons, `mods/base/seasons.yml` and
/// `builds.yml` of the checkout at or above the working directory, read
/// once. For tests, which run without the merge of the mods' declarations.
List<GameProfile> baseProfiles() => _profiles ??= _read();
List<GameProfile>? _profiles;

/// The base profile of the season [id], such as `s1`.
GameProfile baseProfile(String id) => GameProfile.among(baseProfiles(), id);

List<GameProfile> _read() {
  var dir = Directory.current.absolute;
  while (!File('${dir.path}/mods/base/seasons.yml').existsSync()) {
    if (dir.parent.path == dir.path) {
      throw StateError(
        'No mods/base/seasons.yml at or above the working '
        'directory. Run the test from the mcsm checkout.',
      );
    }
    dir = dir.parent;
  }
  List<Map<String, Object?>> records(String file) => [
    for (final r
        in loadYaml(File('${dir.path}/mods/base/$file').readAsStringSync())
            as List)
      {for (final MapEntry(:key, :value) in (r as Map).entries) '$key': value},
  ];
  final builds = records('builds.yml');
  return [
    for (final s in records('seasons.yml'))
      GameProfile.fromRecord(
        s,
        builds: [
          for (final b in builds)
            if (b['season'] == s['id']) b,
        ],
      ),
  ];
}
