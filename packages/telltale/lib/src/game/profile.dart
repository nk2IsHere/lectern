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
    required String keyHex,
  }) : _keyHex = keyHex;

  final GameId id;
  final String season;
  final String title;
  final String exeName;
  final String _keyHex;

  static const s1 = GameProfile._(
    id: GameId.mcsm1,
    season: 's1',
    title: 'Minecraft: Story Mode',
    exeName: 'GameApp.exe',
    keyHex:
        '8CD29B9987DE94A9E69DA5947FCEC1BCCC9C8EDDB1A6669FB28ADDBA9CDEC29AD376627FAECCA7D1D8E6D9D2AB63829F92CC9498D3E4A0',
  );
  static const s2 = GameProfile._(
    id: GameId.mcsm2,
    season: 's2',
    title: 'Minecraft: Story Mode - Season Two',
    exeName: 'Minecraft2.exe',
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
