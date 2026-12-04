import 'dart:typed_data';

import '../crypto/blowfish.dart';

enum GameId { mcsm1, mcsm2 }

/// Static facts per season. Keys: docs/formats/ttarch2.md (ttarchext indices 58/63).
class GameProfile {
  const GameProfile._({
    required this.id,
    required this.season,
    required this.title,
    required this.exeName,
    required this.archivePrefix,
    required this.enlighten,
    required this.builds,
    required this.episodeCount,
    required String keyHex,
  }) : _keyHex = keyHex;

  final GameId id;
  final String season;
  final String title;
  final String exeName;

  /// The start of the season's archive names [LOCAL].
  final String archivePrefix;

  /// Whether the exe holds the direction bases of the Enlighten solvers.
  final bool enlighten;

  /// The builds of the exe that the slicer is traced on.
  final List<TracedBuild> builds;

  /// The season's episodes [LOCAL].
  final int episodeCount;
  final String _keyHex;

  static const s1 = GameProfile._(
    id: GameId.mcsm1,
    season: 's1',
    title: 'Minecraft: Story Mode',
    exeName: 'GameApp.exe',
    archivePrefix: 'MCSM_',
    enlighten: false,
    builds: [
      TracedBuild(
        store: 'GOG',
        sha256:
            '6987132c74e72fb015f38e12a9dcabcd526e63361e2e1c41a91e2ea2de5d8fc4',
        version: '2016.5.17.1283',
      ),
    ],
    episodeCount: 8,
    keyHex:
        '8CD29B9987DE94A9E69DA5947FCEC1BCCC9C8EDDB1A6669FB28ADDBA9CDEC29AD376627FAECCA7D1D8E6D9D2AB63829F92CC9498D3E4A0',
  );
  static const s2 = GameProfile._(
    id: GameId.mcsm2,
    season: 's2',
    title: 'Minecraft: Story Mode - Season Two',
    exeName: 'Minecraft2.exe',
    archivePrefix: 'MC2_',
    enlighten: true,
    builds: [
      TracedBuild(
        store: 'GOG',
        sha256:
            'cbd6cc9761919a94d82c098642b3656ee2d4bef0bd45746b1e3b98da5f12c4ba',
        version: '2017.6.29.321',
      ),
    ],
    episodeCount: 5,
    keyHex:
        '8CD29B9987DE94A9E69EA5947FCEC1BCCC9C8EDDB1A7669FB28ADDBA9CDEC29AD377627FAECCA7D1D8E6D9D2AB64829F92CC9498D3E4A0',
  );
  static const all = [s1, s2];

  /// The season the port assumes when nothing says otherwise.
  static const defaultSeason = s1;

  /// The profile whose [season] is [name] (`s1`, `s2`); an [ArgumentError]
  /// names the known ones otherwise.
  static GameProfile bySeason(String name) {
    for (final p in all) {
      if (p.season == name.toLowerCase()) return p;
    }
    throw ArgumentError.value(
      name,
      'season',
      'unknown season (known: ${all.map((p) => p.season).join(', ')})',
    );
  }

  Uint8List get key => Uint8List.fromList([
    for (var i = 0; i < _keyHex.length; i += 2)
      int.parse(_keyHex.substring(i, i + 2), radix: 16),
  ]);

  Blowfish newCipher() => Blowfish(key, telltale: true);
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
