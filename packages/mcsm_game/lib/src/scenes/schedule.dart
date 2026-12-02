// The preload schedule of an episode and the list of upcoming needs the sim
// keeps from it (the streaming spec in docs/superpowers/specs, "The
// schedule"). Nothing here is game state: no snapshot holds it and the game
// never reads it.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The schedule's version that this reader takes (tools/mcsm cook_schedule).
const _version = 1;

/// One run of a dialog: the files that a start node's run needs, with the
/// second of the run each is first and last needed.
typedef ScheduleRun = ({Int32List files, Float32List first, Float32List last});

/// A node's place in a run: the run's start node and the node's second in
/// it.
typedef ScheduleNode = ({int run, double at});

/// An episode's preload schedule, cooked from the game's preload packages
/// into `cooked/schedule.json` (formats/s2/data-files.md "Preload
/// packages").
class PreloadSchedule {
  PreloadSchedule._(
    this.files,
    this.scenes,
    this.runs,
    this.nodes, {
    required this.common,
    required this.next,
  });

  /// The slice-relative paths of the scheduled files, by index.
  final List<String> files;

  /// Each scene's files, by lower-case scene name.
  final Map<String, Int32List> scenes;

  /// The files that every scene reads, the engine's textures and the font
  /// pages.
  final Int32List common;

  /// The scenes that can follow each scene with the seconds from its open,
  /// by lower-case scene name, from the episode's flow.
  final Map<String, List<({String scene, double after})>> next;

  /// Each dialog's runs by start node id, by lower-case dialog name.
  final Map<String, Map<int, ScheduleRun>> runs;

  /// Each dialog's node places by node id, by lower-case dialog name.
  final Map<String, Map<int, ScheduleNode>> nodes;

  // alloc-cold: once per episode.
  /// The schedule of the episode [slice], or null when it has none or one
  /// of another version.
  static PreloadSchedule? read(String slice) {
    final f = sliceGameFile(slice, 'cooked/schedule.json');
    return f == null ? null : parse(f.readAsString());
  }

  // alloc-cold: once per tool run.
  /// The schedule in file [path], or null when it is missing or of another
  /// version.
  static PreloadSchedule? readFile(String path) {
    final f = File(path);
    return f.existsSync() ? parse(f.readAsStringSync()) : null;
  }

  // alloc-cold: once per episode.
  /// The schedule of the text [json], or null when it is of another version.
  static PreloadSchedule? parse(String json) {
    final j = jsonDecode(json) as Map<String, Object?>;
    if (j['version'] != _version) return null;
    final runs = <String, Map<int, ScheduleRun>>{};
    final nodes = <String, Map<int, ScheduleNode>>{};
    for (final MapEntry(:key, :value)
        in (j['dialogs']! as Map<String, Object?>).entries) {
      final d = value! as Map<String, Object?>;
      runs[key] = {
        for (final MapEntry(key: id, value: v)
            in (d['runs']! as Map<String, Object?>).entries)
          parseHex64(id): _run(v! as List),
      };
      final places = nodes[key] = {};
      for (final MapEntry(key: id, value: v)
          in (d['nodes']! as Map<String, Object?>).entries) {
        final place = v! as List;
        places[parseHex64(id)] = (
          run: parseHex64(place[0] as String),
          at: (place[1] as num).toDouble(),
        );
      }
    }
    return PreloadSchedule._(
      (j['files']! as List).cast<String>(),
      {
        for (final MapEntry(:key, :value)
            in (j['scenes']! as Map<String, Object?>).entries)
          key: Int32List.fromList((value! as List).cast<int>()),
      },
      runs,
      nodes,
      common: Int32List.fromList(
        (j['common'] as List? ?? const []).cast<int>(),
      ),
      next: {
        for (final MapEntry(:key, :value)
            in (j['next'] as Map<String, Object?>? ?? const {}).entries)
          key: [
            for (final MapEntry(key: scene, value: after)
                in (value! as Map<String, Object?>).entries)
              (scene: scene, after: (after! as num).toDouble()),
          ],
      },
    );
  }

  static ScheduleRun _run(List flat) {
    final n = flat.length ~/ 3;
    final files = Int32List(n);
    final first = Float32List(n), last = Float32List(n);
    for (var i = 0; i < n; i++) {
      files[i] = flat[3 * i] as int;
      first[i] = (flat[3 * i + 1] as num).toDouble();
      last[i] = (flat[3 * i + 2] as num).toDouble();
    }
    return (files: files, first: first, last: last);
  }
}

/// The source of an upcoming need, best first.
enum NeedSource {
  /// A dialog node that runs now, from its run's package.
  dialog,

  /// The game's `DlgPreload` or `ScenePreload`.
  preload,

  /// A scene's open, from its package.
  open,

  /// The episode's flow, which lists the scenes that can follow a scene
  /// that opens or is preloaded and the files that every scene reads.
  flow,

  /// A scene that the player predicts, with no time.
  prediction,
}

/// The upcoming needs of the schedule's files: for each file the game time
/// at which it was first listed and the earliest time at which it is
/// needed. A prediction lists a file with no time (infinity).
class PreloadScheduler {
  PreloadScheduler(this.schedule)
    : listedAt = Float64List(schedule.files.length)
        ..fillRange(0, schedule.files.length, double.nan),
      needAt = Float64List(schedule.files.length)
        ..fillRange(0, schedule.files.length, double.infinity),
      sources = Uint8List(schedule.files.length);

  final PreloadSchedule schedule;

  /// The game time at which each file was first listed (NaN: never).
  final Float64List listedAt;

  /// The earliest time at which each file is needed.
  final Float64List needAt;

  /// The [NeedSource] index of each file's earliest need.
  final Uint8List sources;

  /// Files listed by each source, the first time only.
  final listedBy = List<int>.filled(NeedSource.values.length, 0);

  void _need(int file, double now, double at, NeedSource source) {
    if (listedAt[file].isNaN) {
      listedAt[file] = now;
      listedBy[source.index]++;
    }
    if (at < needAt[file] ||
        (at == needAt[file] && source.index < sources[file])) {
      needAt[file] = at;
      sources[file] = source.index;
    }
  }

  /// The earliest time at which each scene that `ScenePreload` asked for
  /// with a time ahead is needed, by lower-case name.
  final sceneNeeds = <String, double>{};

  /// The scenes whose [sceneNeeds] time came earlier since the player took
  /// the last changes, as the game gave their names.
  final scenesChanged = <String>{};

  // alloc-cold: a frame after a ScenePreload.
  /// Returns the scenes of [scenesChanged] with their need times and
  /// clears it.
  List<({String scene, double at})> takeChanged() {
    final out = [
      for (final n in scenesChanged)
        (scene: n, at: sceneNeeds[n.toLowerCase()]!),
    ];
    scenesChanged.clear();
    return out;
  }

  var _commonListed = false;

  // alloc-cold: a scene's open, preload or prediction.
  /// Scene [name]'s package, needed at [at]. A `ScenePreload` with a time
  /// ahead also records the scene's own need, with or without a package.
  /// An open or a preload also lists the scenes that can follow it, each
  /// needed at [at] plus its seconds. The first call lists the files that
  /// every scene reads.
  void scene(String name, double now, double at, NeedSource source) {
    if (!_commonListed) {
      _commonListed = true;
      for (final f in schedule.common) {
        _need(f, now, now, NeedSource.flow);
      }
    }
    final key = name.toLowerCase();
    if (source == NeedSource.open || source == NeedSource.preload) {
      for (final n in schedule.next[key] ?? const []) {
        _files(n.scene.toLowerCase(), now, at + n.after, NeedSource.flow);
      }
    }
    // A ScenePreload without a time ahead (Game.lua's preloads pass 0) says
    // nothing of when the scene shows.
    if (source == NeedSource.preload && at > now) {
      // A need already past is a visit before, and the scene comes again.
      final was = sceneNeeds[key];
      if (was == null || at < was || was < now) {
        sceneNeeds[key] = at;
        scenesChanged.add(name);
      }
    }
    _files(key, now, at, source);
  }

  void _files(String scene, double now, double at, NeedSource source) {
    final files = schedule.scenes[scene];
    if (files == null) return;
    for (final f in files) {
      _need(f, now, at, source);
    }
  }

  // alloc-cold: a dialog node's start.
  /// Node [node] of dialog [dlog] starts at [now] + [lead]: the files of its
  /// run that are still to come, each needed at its second in the run.
  void node(
    String dlog,
    int node,
    double now,
    NeedSource source, {
    double lead = 0,
  }) {
    final d = dlog.toLowerCase();
    final runs = schedule.runs[d];
    if (runs == null) return;
    final place = schedule.nodes[d]?[node];
    final run = runs[place?.run ?? node];
    if (run == null) return;
    final at = place?.at ?? 0;
    final start = now + lead - at;
    for (var i = 0; i < run.files.length; i++) {
      if (run.last[i] < at) continue;
      final first = run.first[i] < at ? at : run.first[i].toDouble();
      _need(run.files[i], now, start + first, source);
    }
  }
}
