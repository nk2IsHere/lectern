import 'package:yaml/yaml.dart';

import 'player_mods.dart';

/// A mistake in a mod's `mouths.yml`, in plain words.
final class ModMouthsError implements Exception {
  const ModMouthsError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// How the speaker's mouth moves in a voice line that the game has none for, a
/// record of a mod's `mouths.yml` (docs/modding.md, "Mouths").
final class ModMouth {
  const ModMouth({
    required this.line,
    required this.length,
    required this.shapes,
  });

  /// The number of the voice line.
  final int line;

  /// The length of its voice in seconds.
  final double length;

  /// The mouth's shapes with the seconds at which they begin.
  final List<(double at, String shape)> shapes;

  /// The names of the shapes. Season One has no `AH`, `NN`, `SS` and `TH`.
  static const names = {
    'Default',
    'AA',
    'AH',
    'EE',
    'FV',
    'I',
    'LL',
    'MM',
    'NN',
    'O',
    'SH',
    'SS', //
    'TH', 'U',
  };
}

// alloc-cold: once per slice with a mod that has the file.
/// Reads the text of a `mouths.yml`. Throws a [ModMouthsError] for a mistake.
List<ModMouth> readModMouths(String text) {
  const file = PlayerMods.mouthsFile;
  final Object? y;
  try {
    y = loadYaml(text);
  } on YamlException catch (e) {
    final line = e.span?.start.line;
    throw ModMouthsError(
      'Its $file has a mistake'
      '${line == null ? '' : ' in line ${line + 1}'}: ${e.message}',
    );
  }
  if (y == null) return const [];
  if (y is! List) throw const ModMouthsError('Its $file is not a list.');
  return List.unmodifiable([for (final (i, r) in y.indexed) _mouth(r, i + 1)]);
}

const _keys = {'line', 'length', 'mouth', 'reason'};

ModMouth _mouth(Object? r, int number) {
  Never fail(String what) => throw ModMouthsError(
    'Its ${PlayerMods.mouthsFile} has a mistake in record $number: $what',
  );
  if (r is! Map) fail('it is not a record.');
  for (final k in r.keys) {
    if (!_keys.contains(k)) fail('it has an unknown "$k".');
  }
  final line = r['line'], length = r['length'], mouth = r['mouth'];
  if (line is! int) fail('its "line" is not the number of a voice line.');
  if (length is! num || length <= 0) fail('its "length" is no time.');
  if (mouth is! String) fail('its "mouth" is not a text.');
  final shapes = <(double, String)>[];
  for (final part in mouth.split(',')) {
    final words = part.trim().split(RegExp(r'\s+'));
    final at = double.tryParse(words.first);
    if (words.length != 2 || at == null) {
      fail('"${part.trim()}" is not a time and a shape.');
    }
    if (!ModMouth.names.contains(words[1])) {
      fail('it has no shape "${words[1]}".');
    }
    if (at < 0 || at > length || shapes.isNotEmpty && at <= shapes.last.$1) {
      fail('the times of its shapes do not go up to its length.');
    }
    shapes.add((at, words[1]));
  }
  return ModMouth(line: line, length: length.toDouble(), shapes: shapes);
}
