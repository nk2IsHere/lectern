// The setup's estimates of the most space that a conversion needs and of
// the time that it has left. Both follow the order of `mcsm game update`
// (`GameUpdateCommand`, `runEach`). Each new season's first episode is made
// alone, then one run of the tool per episode makes the episode's overlay
// and then its female Jesse's, as many runs at once as the Parallel Tasks.
import 'dart:io';
import 'dart:math';

import 'setup_data.dart';

/// The bytes of each season's made overlays for the male Jesse, with the
/// season's own folder and its extra scene, and for the female Jesse, from
/// the workstation's first conversion of both seasons [player, "Space and
/// time estimates"]. The season holds only its first episode's files and
/// each other overlay holds every file that differs from them. A female
/// Jesse's overlay is as large as the male Jesse's.
const overlayBytes = {
  1: (male: 11600000000, female: 11000000000),
  2: (male: 16400000000, female: 15100000000),
};

/// The most bytes that a run of the tool keeps in staging beside the made
/// overlay, for an episode of each season. S2's Ep202 made alone held
/// 4.45 GB for its 3.13 GB overlay, scaled here to each season's largest
/// overlay [player, "Space and time estimates"].
const stagingBytes = {1: 2300000000, 2: 4700000000};

/// The bytes of a new season's first episode staged as loose files before
/// the season and the episode are packed.
const buildBytes = {1: 3300000000, 2: 11200000000};

/// The bytes beside the overlays for the shader cache, the menu's sounds and
/// a reserve for the system.
const spareBytes = 2500000000;

/// One run of `mcsm game update` in the conversion's order, a new season's
/// first episode made alone or the overlays of an episode that are not made
/// yet.
typedef ConvertRun = ({int season, bool first, List<SetupPart> parts});

/// The runs that [episodes] still need, in the order of the tool. A season
/// whose first episode is not made is new, and its first episode comes
/// before every other run.
List<ConvertRun> runsOf(List<SetupEpisode> episodes) {
  final first = <int, SetupEpisode>{};
  for (final e in episodes) {
    first.putIfAbsent(e.season, () => e);
  }
  final builds = <ConvertRun>[
    for (final e in first.values)
      if (!e.male.isDone) (season: e.season, first: true, parts: [e.male]),
  ];
  final rest = <ConvertRun>[];
  for (final e in episodes) {
    final parts = [
      if (!e.male.isDone && first[e.season] != e) e.male,
      if (e.female case final f? when !f.isDone) f,
    ];
    if (parts.isNotEmpty) {
      rest.add((season: e.season, first: false, parts: parts));
    }
  }
  return [...builds, ...rest];
}

/// The episodes of [seasons] that a conversion makes, none of them made.
List<SetupEpisode> episodesOf(List<int> seasons, {required bool female}) => [
  for (final s in seasons)
    for (var n = 1; n <= episodeCountOf(s); n++)
      SetupEpisode(
        'ep$s${n.toString().padLeft(2, '0')}',
        female: female ? const SetupPart() : null,
      ),
];

/// The most bytes on the game folder's disk that the conversion of
/// [episodes] needs from now on with [jobs] runs at once ([spaceOf]) with
/// [spareBytes].
int spaceNeed(List<SetupEpisode> episodes, {required int jobs}) {
  final z = spaceOf(episodes, jobs: jobs);
  return z.made == 0 ? 0 : z.made + z.staging + spareBytes;
}

/// The bytes of the overlays of [episodes] still to make, and the most that
/// the conversion holds beside them with [jobs] runs at once. That is the
/// runs' staging at once or a new season's loose staging while only the
/// first episodes are made, whichever is more.
({int made, int staging}) spaceOf(
  List<SetupEpisode> episodes, {
  required int jobs,
}) {
  final runs = runsOf(episodes);
  var made = 0;
  for (final e in episodes) {
    final z = overlayBytes[e.season]!;
    final n = episodeCountOf(e.season);
    if (!e.male.isDone) made += z.male ~/ n;
    if (e.female case final f? when !f.isDone) made += z.female ~/ n;
  }
  // A new season's first episode is made before every other run, beside
  // the first episodes made before it.
  var build = 0, before = 0;
  for (final r in runs.where((r) => r.first)) {
    before += overlayBytes[r.season]!.male ~/ episodeCountOf(r.season);
    build = max(build, before + buildBytes[r.season]! - made);
  }
  // The runs at once that stage the most, the S2 episodes first.
  final staged = [
    for (final r in runs)
      if (!r.first) stagingBytes[r.season]!,
  ]..sort((a, b) => b.compareTo(a));
  final atOnce = staged.take(max(jobs, 1)).fold(0, (a, b) => a + b);
  return (made: made, staging: max(atOnce, build));
}

/// The bytes of the files under [dir], 0 for a folder that does not exist.
/// A file or folder that the tool deletes during the walk counts as 0.
int folderBytes(String dir) {
  var n = 0;
  try {
    for (final f in Directory(dir).listSync(recursive: true)) {
      if (f is File) n += f.statSync().size.clamp(0, 1 << 50);
    }
  } on FileSystemException {
    return n;
  }
  return n;
}

/// The pace of this computer from the [minutes] that the overlays made so
/// far took and their [base] minutes of [overlayMinutes], null before one
/// is made. The pace starts from the measured computer's with the weight of
/// one S2 overlay. A season's first episode is made alone and faster than
/// the overlays made side by side after it.
double? paceOf(double minutes, double base) {
  if (base <= 0) return null;
  final w = overlayMinutes[2]!;
  return (minutes + w) / (base + w);
}

/// Estimates the time left of [c] at [now] with [jobs] runs of the tool at
/// once. [pace] is this computer's minutes for a minute of
/// [overlayMinutes], null before an overlay is made. An overlay in work has
/// left the larger part of its steps and of its time since its slicing
/// started, at most 95 % of it. A slow step counts down and then holds.
Duration? estimateLeft(
  SetupConversion c,
  double? pace,
  DateTime now, {
  int jobs = 1,
}) {
  final f = pace ?? 1;
  double left(SetupPart p, int season) {
    if (p.isDone) return 0;
    final whole = f * overlayMinutes[season]!;
    if (p.state != ConvertState.converting) return whole;
    var part = p.progress;
    if (p.begun case final b?) {
      part = max(part, now.difference(b).inSeconds / 60 / whole);
    }
    return whole * (1 - min(part, 0.95));
  }

  final runs = runsOf(c.episodes);
  if (runs.isEmpty) return null;
  var alone = 0.0;
  final tasks = <double>[];
  final waiting = <double>[];
  for (final r in runs) {
    final m = r.parts.fold(0.0, (a, p) => a + left(p, r.season));
    if (r.first) {
      alone += m;
    } else if (r.parts.any((p) => p.state == ConvertState.converting)) {
      tasks.add(m);
    } else {
      waiting.add(m);
    }
  }
  while (tasks.length < jobs) {
    tasks.add(0);
  }
  // Each waiting run goes to the task that is free first.
  for (final m in waiting) {
    var i = 0;
    for (var k = 1; k < tasks.length; k++) {
      if (tasks[k] < tasks[i]) i = k;
    }
    tasks[i] += m;
  }
  final minutes = alone + tasks.fold(0.0, max);
  return Duration(seconds: (minutes * 60).round());
}
