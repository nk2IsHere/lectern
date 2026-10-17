// Saves in the player (docs/superpowers/specs/2026-10-14-save-load-
// design.md R2–R5): how a run boots (a new game, the slice seed, or the
// store's checkpoint as the main menu's Continue), the store snapshot a run
// records so a replay reopens it, and the debug saves — a run's route to a
// moment, loaded by replaying it from the run's start.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;

/// Copies the user store at [live] (when it exists) to a new directory
/// under [root]; returns that directory.
String snapshotStore(String live, {required String root}) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp =
      '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}-'
      '${now.microsecondsSinceEpoch % 1000000}';
  var dir = Directory('$root/$stamp');
  for (var n = 2; dir.existsSync(); n++) {
    dir = Directory('$root/$stamp-$n');
  }
  dir.createSync(recursive: true);
  final from = Directory(live);
  if (from.existsSync()) {
    for (final e in from.listSync(recursive: true)) {
      if (e is! File || e.path.endsWith('.tmp')) continue;
      final rel = e.path.substring(from.path.length);
      e.copySync(
        (File('${dir.path}$rel')..parent.createSync(recursive: true)).path,
      );
    }
  }
  return dir.path;
}

/// Boots [g] as a run's start says (spec R2–R3): `continue` (the store's
/// latest checkpoint, or its `save`), `episode` (a new game; `choices`
/// for a later episode, replaced by the set the game read), `debug` (a
/// shipped debug menu button: `script`, `command`) or the slice seed.
void bootRun(GameSession g, Map<String, Object?> start) {
  final set = g.slice.episodeSet ?? 'Minecraft101';
  switch (start['kind']) {
    case 'continue':
      g.bootContinue(set, save: start['save'] as String?);
    case 'load':
      g.bootLoadGame(set, start['bundle']! as String);
    case 'debug':
      g.bootDebugEntry(
        set,
        start['script']! as String,
        start['command'] as String?,
      );
    case 'episode':
      // A later episode reads the earlier ones' choices (`choices`: random,
      // A, B or save); the start records what the game read, so a replay
      // takes the same set.
      final asked = start['choices'] as String? ?? 'random';
      final used = g.bootEpisode(set, choices: asked);
      if (used != null) {
        start['choicesAsked'] ??= asked;
        start['choices'] = used;
      }
    default:
      g.boot();
  }
}

/// A debug save (spec R4): a run's route to a moment.
class DebugSave {
  DebugSave(this.dir, this.json);
  final String dir;
  final Map<String, Object?> json;

  double get t => (json['t'] as num).toDouble();
  int get frame => (json['frame'] as num).toInt();
  String get scene => json['scene'] as String? ?? '';
  String get label => json['label'] as String? ?? dir;
  String get route => '$dir/route.jsonl';

  /// The game save of the moment F5 took (its own store), the start to
  /// fall back on when the route no longer replays (another build); null
  /// for saves made before it existed.
  Map<String, Object?>? get fallback =>
      File('$dir/store/bundles/_mcsm_moment.bundle.json').existsSync()
      ? {'kind': 'load', 'bundle': '_mcsm_moment.bundle', 'store': '$dir/store'}
      : null;
}

/// Writes `saves/<n>/` under [runDir]: `save.json` and the route.
Directory writeDebugSave(
  Directory runDir, {
  required String route,
  required double t,
  required int frame,
  required String scene,
  required String slice,
}) {
  final root = Directory('${runDir.path}/saves')..createSync(recursive: true);
  var n = 1;
  while (Directory('${root.path}/$n').existsSync()) {
    n++;
  }
  final dir = Directory('${root.path}/$n')..createSync();
  File('${dir.path}/route.jsonl').writeAsStringSync(route);
  final run = runDir.uri.pathSegments.where((p) => p.isNotEmpty).last;
  File('${dir.path}/save.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'label':
          '${scene.replaceAll('.scene', '')} ${t.toStringAsFixed(1)} s '
          '($run #$n)',
      't': t,
      'frame': frame,
      'scene': scene,
      'slice': slice,
    }),
  );
  return dir;
}

/// The debug saves under [runsRoot] (`<run>/saves/<n>/save.json`), newest
/// first, at most [limit].
List<DebugSave> debugSaves(String runsRoot, {int limit = 40}) {
  final root = Directory(runsRoot);
  if (!root.existsSync()) return const [];
  // Paths joined by name with '/' (as writeDebugSave joins them): a listing
  // on Windows joins with a backslash, and a save must have one path.
  String name(FileSystemEntity e) =>
      e.uri.pathSegments.where((p) => p.isNotEmpty).last;
  final runs = [
    for (final d in root.listSync().whereType<Directory>())
      if (Directory('${d.path}/saves').existsSync()) '$runsRoot/${name(d)}',
  ]..sort((a, b) => b.compareTo(a));
  final out = <DebugSave>[];
  for (final run in runs) {
    final saves = [
      for (final d in Directory('$run/saves').listSync().whereType<Directory>())
        if (int.tryParse(name(d)) case final n?) (n, '$run/saves/$n'),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, dir) in saves) {
      final f = File('$dir/save.json');
      if (!f.existsSync()) continue;
      out.add(
        DebugSave(
          dir,
          jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
        ),
      );
      if (out.length >= limit) return out;
    }
  }
  return out;
}

/// The store's game saves of [g] by bundle: (bundle, its script and
/// checkpoint dialog node).
List<(String, String)> gameSaveRows(GameSession g) {
  final node = symbolOfLua('SaveLoad - Checkpoint Dialog Node');
  return [
    for (final MapEntry(key: name, value: save) in g.saveGames.entries)
      (
        name,
        [
          save.script,
          for (final e
              in g.bundles[name]?.entries ??
                  const <MapEntry<String, PropSet>>[])
            if (e.key.startsWith('"logic_saveload:'))
              if (e.value.get(node)?.value case final String n) n,
        ].join(' · '),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

/// What the launcher offers: the store's game saves (read-only) and the
/// shipped debug menu's buttons, from one throw-away session of [slice].
({List<(String, String)> saves, List<DebugMenuEntry> debugMenu, int episode})
launcherData(String slice, String? store) {
  final g = GameSession(
    slice,
    time: () => 0,
    store: store == null ? null : UserStore(store, writable: false),
  );
  final saves = gameSaveRows(g);
  final set = g.slice.episodeSet;
  return (
    saves: saves,
    debugMenu: g.debugMenuEntries(),
    episode: set == null ? 1 : g.episodeNumber(set),
  );
}
