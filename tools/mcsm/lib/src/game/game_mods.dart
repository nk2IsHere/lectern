import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

/// The mods of the repository: `mods/<name>/` with its `metadata.yml`, our
/// own files that the game folder points to (the Flutter UI design in
/// docs/superpowers/specs). The base declarations' folder is not one of
/// them: the tools read it under every game folder without a pointer. Neither
/// is a mod for the Mods page ([PlayerMods.isShipped]), which the player
/// reads itself.
List<String> repoMods(String repo) {
  final dir = Directory('$repo/mods');
  if (!dir.existsSync()) return const [];
  return [
    for (final d in listSlashed(dir).whereType<Directory>())
      if (File('${d.path}/${SliceOverlays.metadataFile}').existsSync() &&
          d.path != '${slashed(repo)}/${Declarations.baseFolder}' &&
          !PlayerMods.isShipped(d.path))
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

/// The extensions of the works we made that a mod may hold in a folder its
/// `metadata.yml` names under `made:` with the tool that made them (S1's
/// episode art, rendered and graded in our own style; CLAUDE.md "Hard
/// rules").
const modMadeKinds = {'.png'};

/// The extensions of the files in a mod's Dart packages, whose shaders are
/// GLSL.
const modPackageFileKinds = {
  '.dart',
  '.yaml',
  '.md',
  '.glsl',
  '.vert',
  '.frag',
  '.comp',
};

/// What is wrong with the repository's mod [name] for the game folder
/// [game]: a missing pointer (made unless [check]), a dependency the folder
/// lacks, a file of a kind a mod does not hold, a module file whose shipped
/// script no overlay it applies to has, a package of its metadata's
/// `packages:` that the repository lacks and a package that changed after
/// the mod's last commit outside its packages. Each entry is a line to
/// print; the second list says what was done.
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
  final made = [
    if (meta?['made'] case final Map m)
      for (final k in m.keys) '$k',
  ];
  for (final d in deps) {
    if (!File('$game/$d/${SliceOverlays.metadataFile}').existsSync()) {
      problems.add('depends on $d, which the game folder lacks');
    }
  }
  // A packed mod is checked by its archives' paths and its loose files.
  for (final e in overlayEntries(dir, '', recursive: true)) {
    if (e.file == null || e.rel == SliceOverlays.metadataFile) continue;
    final rel = e.rel;
    final inPackages = rel.startsWith('${SliceOverlays.modPackages}/');
    // A package's resolution and build output are the tools' own files.
    if (inPackages &&
        rel
            .split('/')
            .any(
              (p) => p.startsWith('.') || p == 'build' || p == 'pubspec.lock',
            )) {
      continue;
    }
    final kinds = inPackages ? modPackageFileKinds : modFileKinds;
    final dot = rel.lastIndexOf('.');
    final ext = dot < 0 ? '' : rel.substring(dot).toLowerCase();
    if (modMadeKinds.contains(ext) && made.any((m) => rel.startsWith('$m/'))) {
      continue;
    }
    if (!kinds.contains(ext)) {
      problems.add('$rel is not a file a mod holds (${kinds.join(', ')})');
    }
  }
  // A module file runs after the shipped script of its name: one of the
  // overlays it applies to must have that script.
  for (final (scripts, overlays) in [
    ('scripts', deps),
    for (final d in deps) ('$d/scripts', [d]),
  ]) {
    for (final e in overlayEntries(dir, scripts)) {
      if (e.file == null) continue;
      final stem = e.rel.substring(e.rel.lastIndexOf('/') + 1);
      final base = stem.substring(0, stem.lastIndexOf('.'));
      final shipped = overlays.any(
        (o) =>
            overlayGameFile('$game/$o', 'scripts/$base.luac') != null ||
            overlayGameFile('$game/$o', 'scripts/$base.lua') != null,
      );
      if (!shipped) {
        problems.add('${e.rel}: no shipped $base in ${overlays.join(', ')}');
      }
    }
  }
  final names = [for (final p in meta?['packages'] as List? ?? const []) '$p'];
  if (names.isNotEmpty) {
    final dirs = repoPackages(repo);
    final paths = <String>[];
    for (final n in names) {
      if (dirs[n] case final d?) {
        paths.add(d);
      } else {
        problems.add('names the package $n, which the repository lacks');
      }
    }
    final own = await _lastCommit(repo, [
      'mods/$name',
      ':(exclude)mods/$name/${SliceOverlays.modPackages}',
    ]);
    final theirs = paths.isEmpty ? null : await _lastCommit(repo, paths);
    if (own != null && theirs != null && theirs.$2 > own.$2) {
      problems.add(
        'its packages changed after it (${theirs.$1} after ${own.$1}): look '
        'at the mod against ${names.join(', ')}',
      );
    }
  }
  return (problems, done);
}

/// Returns the Dart packages of [repo] by name, each as its folder relative
/// to the repository. It looks in packages/, apps/, tools/ and the mods'
/// packages/ folders.
Map<String, String> repoPackages(String repo) {
  final out = <String, String>{};
  for (final parent in [
    'packages',
    'apps',
    'tools',
    for (final m in repoMods(repo)) 'mods/$m/${SliceOverlays.modPackages}',
  ]) {
    final d = Directory('$repo/$parent');
    if (!d.existsSync()) continue;
    for (final p in listSlashed(d).whereType<Directory>()) {
      final spec = File('${p.path}/pubspec.yaml');
      if (!spec.existsSync()) continue;
      final name = (loadYaml(spec.readAsStringSync()) as Map?)?['name'];
      if (name is String) out[name] = p.path.substring(repo.length + 1);
    }
  }
  return out;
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
