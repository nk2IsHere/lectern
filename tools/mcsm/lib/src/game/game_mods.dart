import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

/// The mods of the repository: `mods/<name>/` with its `metadata.yml`, our
/// own files that the game folder points to (the Flutter UI design in
/// docs/superpowers/specs).
List<String> repoMods(String repo) {
  final dir = Directory('$repo/mods');
  if (!dir.existsSync()) return const [];
  return [
    for (final d in dir.listSync().whereType<Directory>())
      if (File('${d.path}/${SliceOverlays.metadataFile}').existsSync())
        d.path.substring(d.path.lastIndexOf('/') + 1),
  ]..sort();
}

/// The pointer of the game folder [game] to the repository's mod [name].
String modPointer(String game, String name) => '$game/$name.yml';

/// The text of a pointer to the repository's mod [name]: its path relative
/// to the repository, so each checkout's player reads its own mod.
String modPointerText(String name) =>
    '# $name: a mod of the repository that runs (its mods/$name/).\n'
    'path: mods/$name\n';

/// The extensions of the files a mod may hold: our own code and text. A
/// file of the installs, extracted or converted, does not go into git.
const modFileKinds = {'.lua', '.yml', '.md'};

/// What is wrong with the repository's mod [name] for the game folder
/// [game]: a missing pointer (made unless [check]), a dependency the folder
/// lacks, a file of a kind a mod does not hold, a module file whose shipped
/// script no overlay it applies to has, and code that changed after the
/// mod's last commit (the `code:` paths of its metadata). Each entry is a
/// line to print; the second list says what was done.
Future<(List<String>, List<String>)> checkMod(
  String repo,
  String game,
  String name, {
  required bool check,
}) async {
  final problems = <String>[], done = <String>[];
  final dir = '$repo/mods/$name';
  final meta =
      loadYaml(File('$dir/${SliceOverlays.metadataFile}').readAsStringSync())
          as Map?;
  final pointer = File(modPointer(game, name));
  if (!pointer.existsSync()) {
    if (check) {
      problems.add('no pointer $name.yml in the game folder');
    } else {
      pointer.writeAsStringSync(modPointerText(name));
      done.add('wrote ${pointer.path}');
    }
  }
  final deps = SliceOverlays.dependenciesOf(meta);
  for (final d in deps) {
    if (!File('$game/$d/${SliceOverlays.metadataFile}').existsSync()) {
      problems.add('depends on $d, which the game folder lacks');
    }
  }
  for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(dir.length + 1);
    final dot = rel.lastIndexOf('.');
    if (dot < 0 || !modFileKinds.contains(rel.substring(dot).toLowerCase())) {
      problems.add(
        '$rel is not a file a mod holds (${modFileKinds.join(', ')})',
      );
    }
  }
  // A module file runs after the shipped script of its name: one of the
  // overlays it applies to must have that script.
  for (final (scripts, overlays) in [
    ('$dir/scripts', deps),
    for (final d in deps) ('$dir/$d/scripts', [d]),
  ]) {
    final folder = Directory(scripts);
    if (!folder.existsSync()) continue;
    for (final f in folder.listSync().whereType<File>()) {
      final stem = f.path.substring(f.path.lastIndexOf('/') + 1);
      final base = stem.substring(0, stem.lastIndexOf('.'));
      final shipped = overlays.any(
        (o) =>
            File('$game/$o/scripts/$base.luac').existsSync() ||
            File('$game/$o/scripts/$base.lua').existsSync(),
      );
      if (!shipped) {
        problems.add(
          '${f.path.substring(dir.length + 1)}: no shipped $base in '
          '${overlays.join(', ')}',
        );
      }
    }
  }
  final code = [for (final c in meta?['code'] as List? ?? const []) '$c'];
  if (code.isNotEmpty) {
    final own = await _lastCommit(repo, ['mods/$name']);
    final theirs = await _lastCommit(repo, code);
    if (own != null && theirs != null && theirs.$2 > own.$2) {
      problems.add(
        'its code changed after it (${theirs.$1} after ${own.$1}): look at '
        'the mod against ${code.join(', ')}',
      );
    }
  }
  return (problems, done);
}

/// The last commit that touched [paths]: its short hash and commit time.
Future<(String, int)?> _lastCommit(String repo, List<String> paths) async {
  final r = await Process.run('git', [
    '-C',
    repo,
    'log',
    '-1',
    '--format=%h %ct',
    '--',
    ...paths,
  ]);
  final p = r.stdout.toString().trim().split(' ');
  return p.length == 2 ? (p[0], int.parse(p[1])) : null;
}
