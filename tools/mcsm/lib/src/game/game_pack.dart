import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_metadata.dart';

/// The files an episode's boot reads first, before its schedule's scenes.
const _boot = ['manifest.json', 'assets.json', 'cooked/schedule.json'];

// alloc-cold: once per overlay that a tool packs.
/// The paths of the overlay [name] of the game folder [game] in the order
/// of first need (the overlay archives spec in docs/superpowers/specs). An
/// episode's come from its own `cooked/schedule.json`, a season's from the
/// schedules of the episodes that depend on it, by name. The paths that
/// no schedule places come after them, by path, and a path the overlay
/// does not hold is skipped by the pack.
List<String> needOrder(String game, String name) {
  final dir = '$game/$name';
  if (overlayGameFile(dir, 'cooked/schedule.json') != null) {
    return episodeOrder(dir);
  }
  final episodes = [
    for (final e in listSlashed(Directory(game)).whereType<Directory>())
      if (!baseNameOf(e.path).contains('.') &&
          _dependsOn(e.path, name) &&
          SliceOverlays.playable(e.path))
        e.path,
  ]..sort();
  return [for (final e in episodes) ..._scheduled(e)];
}

bool _dependsOn(String dir, String name) =>
    SliceOverlays.dependenciesOf(overlayMetadata(dir)).contains(name);

// alloc-cold: once per episode that a tool packs.
/// The order of first need of the episode overlay [dir]: its boot and its
/// cooked records, the files that every scene reads, then each scene of its
/// schedule in the schedule's order with its cooked folder and its
/// scheduled files, then its programs. The files of a folder come by path.
List<String> episodeOrder(String dir) {
  final out = [..._boot, ..._files(dir, 'cooked')];
  final cooked = {
    for (final e in overlayEntries(dir, 'cooked'))
      if (e.file == null) e.rel.toLowerCase(): e.rel,
  };
  final schedule = _schedule(dir);
  if (schedule != null) {
    final files = (schedule['files'] as List).cast<String>();
    for (final i in _common(schedule)) {
      out.add(files[i]);
    }
    for (final MapEntry(:key, :value) in (schedule['scenes'] as Map).entries) {
      final stem = '$key'.toLowerCase().replaceFirst(RegExp(r'\.scene$'), '');
      if (cooked['cooked/$stem'] case final folder?) {
        out.addAll(_files(dir, folder, recursive: true));
      }
      for (final i in (value as List).cast<int>()) {
        out.add(files[i]);
      }
    }
  }
  for (final programs in ['cooked/shaders', 'shaders']) {
    out.addAll(_files(dir, programs, recursive: true));
  }
  return out;
}

/// The files of the folder [rel] of the overlay [dir] by path, the same in
/// either form and on every file system.
List<String> _files(String dir, String rel, {bool recursive = false}) => [
  for (final e in overlayEntries(dir, rel, recursive: recursive))
    if (e.file != null) e.rel,
]..sort();

/// The scheduled files of the episode [dir], those that every scene reads
/// and then each scene's in the order of its scenes.
List<String> _scheduled(String dir) {
  final schedule = _schedule(dir);
  if (schedule == null) return const [];
  final files = (schedule['files'] as List).cast<String>();
  return [
    for (final i in _common(schedule)) files[i],
    for (final ids in (schedule['scenes'] as Map).values)
      for (final i in (ids as List).cast<int>()) files[i],
  ];
}

/// The schedule's files that every scene reads (none in a schedule cooked
/// before them).
List<int> _common(Map schedule) =>
    (schedule['common'] as List? ?? const []).cast<int>();

Map? _schedule(String dir) {
  final f = overlayGameFile(dir, 'cooked/schedule.json');
  if (f == null) return null;
  final j = jsonDecode(f.readAsString());
  return j is Map ? j : null;
}

// alloc-cold: once per overlay that a tool marks.
/// Adds the step [step] to the `provenance:` of the overlay [dir]'s
/// `metadata.yml` and changes nothing else in it.
void markOverlay(String dir, MadeStep step) {
  final f = File('$dir/${SliceOverlays.metadataFile}');
  if (!f.existsSync()) {
    throw StateError('mark $dir: no ${SliceOverlays.metadataFile} there.');
  }
  final lines = f.readAsLinesSync();
  final entry = [
    if (step.at != null) ...[
      '  - at: "${step.at}"',
      '    step: ${jsonEncode(step.step)}',
    ] else
      '  - step: ${jsonEncode(step.step)}',
  ];
  final at = lines.indexWhere((l) => l.trimRight() == 'provenance:');
  if (at < 0) {
    lines
      ..add(
        "# How it was made, oldest first: the commit of each step's code "
        'and what it did (written by the tools).',
      )
      ..add('provenance:')
      ..addAll(entry);
  } else {
    var end = at + 1;
    while (end < lines.length && lines[end].startsWith('  ')) {
      end++;
    }
    lines.insertAll(end, entry);
  }
  f.writeAsStringSync('${lines.join('\n')}\n');
}

/// Packs the overlay [dir] with [packOverlay] on an isolate of its own,
/// every entry read back. The isolate gets only these arguments, as a
/// closure that held a caller's sink could not be sent to it.
Future<int> packOverlayApart(
  String dir, {
  List<String> order = const [],
  Set<String> remove = const {},
  Map<String, GameFile> add = const {},
  Map<String, int> times = const {},
  bool reorder = true,
}) => Isolate.run(
  () => packOverlay(
    dir,
    order: order,
    remove: remove,
    add: add,
    times: times,
    reorder: reorder,
    check: true,
  ),
);
