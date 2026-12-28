import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:yaml/yaml.dart';

import 'list_slashed.dart';
import 'player_mods.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// A mistake in a mod's `restore.yml`, in plain words.
final class ModRestoresError implements Exception {
  const ModRestoresError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A file of the shipped game that the converted game leaves out and a mod
/// uses, by its name in the game's archives (docs/modding.md, "Restore").
final class Restore {
  const Restore(this.file, {this.skeleton});
  final String file;

  /// The skeleton that a clip moves, null for any other file.
  final String? skeleton;

  @override
  String toString() => skeleton == null ? file : '$file $skeleton';
}

/// The kinds of files that a mod can restore.
const restoreKinds = ['.chore', '.anm'];

// alloc-cold: once per look for files to restore.
/// Reads the text of a `restore.yml`. Throws a [ModRestoresError] for a
/// mistake.
List<Restore> readModRestores(String text) {
  const file = PlayerMods.restoreFile;
  final Object? y;
  try {
    y = loadYaml(text);
  } on YamlException catch (e) {
    final line = e.span?.start.line;
    throw ModRestoresError(
      'Its $file has a mistake'
      '${line == null ? '' : ' in line ${line + 1}'}: ${e.message}',
    );
  }
  if (y == null) return const [];
  if (y is! List) throw const ModRestoresError('Its $file is not a list.');
  return List.unmodifiable([
    for (final (i, r) in y.indexed) ..._restores(r, i + 1),
  ]);
}

const _keys = {'files', 'skeleton', 'reason'};
final _name = RegExp(r'^[\w ().#&+-]+\.[a-z0-9]+$', caseSensitive: false);

List<Restore> _restores(Object? r, int number) {
  Never fail(String what) => throw ModRestoresError(
    'Its ${PlayerMods.restoreFile} has a mistake in record $number: $what',
  );
  if (r is! Map) fail('it is not a record.');
  for (final k in r.keys) {
    if (!_keys.contains(k)) fail('it has an unknown "$k".');
  }
  final files = r['files'], skeleton = r['skeleton'];
  if (files is! List || files.isEmpty) fail('it has no list of "files".');
  if (skeleton != null && !'$skeleton'.toLowerCase().endsWith('.skl')) {
    fail('its "skeleton" is not the name of a .skl file.');
  }
  return [
    for (final f in files)
      () {
        final low = '$f'.toLowerCase();
        if (!_name.hasMatch(low)) fail('"$f" is not the name of a file.');
        if (!restoreKinds.any(low.endsWith)) {
          fail('"$f" is not a ${restoreKinds.join(' or a ')} file.');
        }
        if (low.endsWith('.anm') != (skeleton != null)) {
          fail('a clip (.anm) and a "skeleton" go together.');
        }
        return Restore('$f', skeleton: skeleton == null ? null : '$skeleton');
      }(),
  ];
}

/// The files that the player's mods restore from the player's own copy of the
/// shipped game. `mcsm mods prepare` converts them into [PlayerMod.restored]
/// with a [record].
abstract final class ModRestores {
  /// The file beside the restored files with [stampOf], the files of each
  /// overlay and the reason for each one that could not be restored.
  static const record = 'restored.json';

  /// The number of the form of the restored files. A change makes them again.
  static const _form = 1;

  // alloc-cold: once per look for files to restore.
  /// The files that [m] restores for the overlays of the game folder [game]:
  /// those of `<name>/restore.yml` for the episode of that name and for its
  /// halves, such as `ep107_male`. A list with a mistake counts as absent.
  static Map<String, List<Restore>> of(PlayerMod m, String game) {
    final out = <String, List<Restore>>{};
    for (final e in listSlashed(Directory(m.dir), followLinks: false)) {
      final f = File('${e.path}/${PlayerMods.restoreFile}');
      if (e is! Directory || !f.existsSync()) continue;
      final List<Restore> files;
      try {
        files = readModRestores(f.readAsStringSync());
      } on Exception {
        continue;
      }
      if (files.isEmpty) continue;
      final name = baseNameOf(e.path);
      for (final half in _halves(game, name)) {
        out[half] = files;
      }
    }
    return out;
  }

  /// The overlay [name] of [game] and those of its options.
  static List<String> _halves(String game, String name) {
    if (!Directory(game).existsSync()) return const [];
    return [
      for (final e in listSlashed(Directory(game)))
        if (baseNameOf(e.path) case final n
            when n == name || n.startsWith('${name}_') && !n.contains('.'))
          if (File('${e.path}/${SliceOverlays.metadataFile}').existsSync()) n,
    ]..sort();
  }

  // alloc-cold: once per look for files to restore.
  /// A hash of the [files] that a mod restores and of the seasons'
  /// [installs], the folders of the shipped games by season. A folder that
  /// is gone or back changes it.
  static String stampOf(
    Map<String, List<Restore>> files,
    Map<Object?, Object?> installs,
  ) {
    final lines = [
      '$_form',
      for (final MapEntry(:key, :value) in files.entries) '$key $value',
      for (final MapEntry(:key, :value) in installs.entries)
        '$key $value ${Directory('$value').existsSync()}',
    ];
    return '${sha256.convert(utf8.encode(lines.join('\n')))}';
  }

  // alloc-cold: once per look for files to restore.
  /// Whether `mcsm mods prepare` has not yet tried to restore the files of
  /// [m] for the game folder [game] from [installs]. A file that it could not
  /// restore is not tried again until the list or the installs change.
  static bool wanted(PlayerMod m, String game, Map<Object?, Object?> installs) {
    if (m.problem != null) return false;
    final files = of(m, game);
    return files.isNotEmpty && _record(m)?['stamp'] != stampOf(files, installs);
  }

  // alloc-cold: once per slice.
  /// The paths of the files that [m] restored for the overlay [name], in
  /// lower case.
  static Set<String> restoredFor(PlayerMod m, String name) {
    final files = _record(m)?['files'];
    final own = files is Map ? files[name] : null;
    return {
      if (own is List)
        for (final f in own) '$f'.toLowerCase(),
    };
  }

  static Map<Object?, Object?>? _record(PlayerMod m) {
    try {
      final j = jsonDecode(File('${m.restored}/$record').readAsStringSync());
      return j is Map ? j : null;
    } on Exception {
      return null;
    }
  }
}
