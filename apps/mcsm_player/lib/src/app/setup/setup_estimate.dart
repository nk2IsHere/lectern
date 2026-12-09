// The setup's estimates of the most space that a conversion needs and of
// the time that it has left. Both follow the order of `mcsm game update`
// (`GameUpdateCommand`, `runUpdate`). One run of the tool makes a new
// season from its first episode, and one run per episode makes the
// episode's overlay and then the overlays of its options, such as the
// female Jesse's. With one Parallel Task the new seasons come first and
// then the episodes. With more, as many runs go at once as the Parallel
// Tasks. The new seasons' runs go first, and
// each season's other runs put their overlays in place once its own first
// episode is made. A task that waits for a new season meanwhile stages the
// slice of one of its episodes, as many as the tasks that the new seasons
// leave. A season is balanced once its overlays are made, beside the runs
// of the other season. The balances run one after another.
import 'dart:io';
import 'dart:math';

import 'setup_data.dart';
import 'setup_progress.dart' show stepStart;

/// The bytes of [season]'s overlays before its balance and after it, with
/// the overlays of [options] beside the episodes' own, from the measured
/// estimates (`estimates.yml`). The episodes' own part holds the season
/// with its episodes and its extra scene. An option's part is what its
/// overlays add.
({int before, int after}) seasonBytesOf(
  int season, {
  Iterable<String> options = const [],
}) {
  final base = optionEstimate(season);
  var before = base.overlayBytes!, after = base.balancedBytes!;
  for (final o in options) {
    final e = optionEstimate(season, o);
    before += e.overlayBytes!;
    after += e.balancedBytes!;
  }
  return (before: before, after: after);
}

/// The most bytes that the balance of [season] holds beside the game folder
/// while it runs, with the overlays of [options] made.
int balancePeakOf(int season, {Iterable<String> options = const []}) =>
    optionEstimate(season, options.lastOrNull).balanceBytes!;

/// The bytes of one overlay of [season]'s episodes for [option], the
/// episode's own for null.
int episodeBytesOf(int season, [String? option]) =>
    optionEstimate(season, option).overlayBytes! ~/ episodeCountOf(season);

/// One run of `mcsm game update` in the conversion's order, a new season's
/// first episode made alone or the overlays of an episode that are not made
/// yet, each with its minutes of [overlayMinutesOf]. A run whose first part
/// is the episode's own overlay has [own].
typedef ConvertRun = ({
  int season,
  bool first,
  bool own,
  List<({SetupPart part, double base})> parts,
});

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
      if (!e.base.isDone)
        (
          season: e.season,
          first: true,
          own: true,
          parts: [
            (part: e.base, base: overlayMinutesOf(e.season, first: true)),
          ],
        ),
  ];
  final rest = <ConvertRun>[];
  for (final e in episodes) {
    final parts = [
      if (!e.base.isDone && first[e.season] != e)
        (part: e.base, base: overlayMinutesOf(e.season)),
      for (final MapEntry(key: o, value: p) in e.options.entries)
        if (!p.isDone) (part: p, base: overlayMinutesOf(e.season, option: o)),
    ];
    if (parts.isNotEmpty) {
      rest.add((
        season: e.season,
        first: false,
        own: !e.base.isDone,
        parts: parts,
      ));
    }
  }
  return [...builds, ...rest];
}

/// The episodes of [seasons] that a conversion makes with the overlays of
/// [options], none of them made.
List<SetupEpisode> episodesOf(
  List<int> seasons, {
  Iterable<String> options = const [],
}) => [
  for (final e in plannedEpisodes(seasons))
    SetupEpisode(e, options: {for (final o in options) o: const SetupPart()}),
];

/// The most bytes on the game folder's disk that the conversion of
/// [episodes] and the [balances] that wait need from now on with [jobs]
/// runs at once ([spaceOf]) with [spareBytes]. Without [balances] every
/// season of [episodes] is balanced.
int spaceNeed(
  List<SetupEpisode> episodes, {
  required int jobs,
  Map<int, SetupPart>? balances,
}) {
  final z = spaceOf(episodes, jobs: jobs, balances: balances);
  if (z.made == 0 && z.balance == 0) return 0;
  return max(z.made + z.staging, z.balance) + spareBytes;
}

/// The bytes of the overlays of [episodes] still to make, the most that
/// the conversion holds beside them with [jobs] runs at once and the most
/// that the [balances] still to run take from now on. The runs' part is the
/// runs' staging at once or the new seasons' loose staging while only the
/// first episodes are made, whichever is more. A balance takes the
/// overlays made before it with its own peak beside them, less what the
/// balances before it saved. The staging of the runs that go on beside it
/// adds to it.
({int made, int staging, int balance}) spaceOf(
  List<SetupEpisode> episodes, {
  required int jobs,
  Map<int, SetupPart>? balances,
}) {
  final runs = runsOf(episodes);
  var made = 0;
  for (final e in episodes) {
    made += _unmade(e);
  }
  // The new seasons' first episodes are made before every other run, one
  // after the other with one task, else side by side with their loose
  // stagings at once. With more than one task the other season's runs go on
  // beside a new season's first episode once their own season is made, its
  // overlays made and as many runs staged as the other tasks.
  var build = 0, before = 0, together = 0;
  final firsts = [
    for (final r in runs)
      if (r.first) r.season,
  ];
  for (final season in firsts) {
    before += episodeBytesOf(season);
    build = max(build, before + seasonEstimate(season).buildBytes! - made);
    together += seasonEstimate(season).buildBytes!;
  }
  if (jobs > 1) {
    build = max(build, before + together - made);
    // The slices staged beside the first episodes, as many as the tasks that
    // they leave, the largest first.
    int largest(Iterable<ConvertRun> rs, int n) {
      final bytes = [for (final r in rs) seasonEstimate(r.season).stagingBytes!]
        ..sort((a, b) => b.compareTo(a));
      return bytes.take(max(0, n)).fold(0, (a, b) => a + b);
    }

    bool stages(ConvertRun r) => !r.first && r.own && firsts.contains(r.season);
    build = max(
      build,
      before +
          together +
          largest(runs.where(stages), jobs - firsts.length) -
          made,
    );
    // A new season's first episode beside the other season's runs once that
    // season is made, and beside its own episodes' stages.
    for (final season in firsts) {
      final others = made - _seasonMade(episodes, season);
      final first = episodeBytesOf(season);
      for (final other in firsts) {
        if (other == season) continue;
        final beside = runs.where(
          (r) =>
              !r.first &&
              (r.season == other || (r.season == season && stages(r))),
        );
        build = max(
          build,
          others +
              first +
              seasonEstimate(season).buildBytes! +
              largest(beside, jobs - 1) -
              made,
        );
      }
    }
  }
  // The runs at once that stage the most, the S2 episodes first.
  final staged = [
    for (final r in runs)
      if (!r.first) seasonEstimate(r.season).stagingBytes!,
  ]..sort((a, b) => b.compareTo(a));
  final atOnce = staged.take(max(jobs, 1)).fold(0, (a, b) => a + b);
  final options = SetupConversion(episodes: episodes).madeOptions;
  bool waits(int season) =>
      balances == null || !(balances[season]?.isDone ?? true);
  final pending = [
    for (final season in declaredSeasons())
      if (episodes.any((e) => e.season == season) && waits(season)) season,
  ];
  // The overlays still to make up to each season's balance. Those are the
  // overlays of the season and of the seasons before it with the first
  // episodes of the later seasons, which are made before every other run.
  int madeUpTo(int season) {
    var n = 0;
    for (final e in episodes) {
      final first = e.number == 1;
      if (e.season > season && !first) continue;
      if (!e.base.isDone) n += episodeBytesOf(e.season);
      if (e.season > season) continue;
      n += _unmade(e) - (e.base.isDone ? 0 : episodeBytesOf(e.season));
    }
    return n;
  }

  var balance = 0, saved = 0;
  for (final (i, season) in pending.indexed) {
    final last = i == pending.length - 1;
    balance = max(
      balance,
      (last ? made : madeUpTo(season) + atOnce) -
          saved +
          balancePeakOf(season, options: options),
    );
    final z = seasonBytesOf(season, options: options);
    saved += z.before - z.after;
  }
  return (made: made, staging: max(atOnce, build), balance: balance);
}

/// The bytes of [season]'s overlays of [episodes] still to make.
int _seasonMade(List<SetupEpisode> episodes, int season) {
  var n = 0;
  for (final e in episodes) {
    if (e.season == season) n += _unmade(e);
  }
  return n;
}

/// The bytes of [e]'s overlays still to make, its own and its options'.
int _unmade(SetupEpisode e) {
  var n = e.base.isDone ? 0 : episodeBytesOf(e.season);
  for (final MapEntry(key: o, value: p) in e.options.entries) {
    if (!p.isDone) n += episodeBytesOf(e.season, o);
  }
  return n;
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
/// far took and their [base] minutes of [overlayMinutesOf], null before
/// one is made. The pace starts from the measured computer's with the
/// weight of one overlay of the season whose overlays take the longest.
double? paceOf(double minutes, double base) {
  if (base <= 0) return null;
  final w = declaredSeasons()
      .map((s) => optionEstimate(s).overlayMinutes!)
      .fold(0.0, max);
  return (minutes + w) / (base + w);
}

/// The pace of [paceOf] at [now] with each overlay of [episodes] in work
/// that has taken longer than its minutes at that pace counted as made
/// now. A slow overlay raises the pace while it runs and not all at once
/// when it is made.
double? paceAt(
  double minutes,
  double base,
  List<SetupEpisode> episodes,
  DateTime now,
) {
  final f = paceOf(minutes, base) ?? 1;
  for (final e in episodes) {
    for (final (p, option) in [
      (e.base, null),
      for (final MapEntry(:key, :value) in e.options.entries) (value, key),
    ]) {
      final b = p.begun;
      if (p.state != ConvertState.converting || b == null) continue;
      final whole = overlayMinutesOf(
        e.season,
        first: e.number == 1 && option == null,
        option: option,
      );
      final spent = now.difference(b).inSeconds / 60;
      if (spent > f * whole) {
        minutes += spent;
        base += whole;
      }
    }
  }
  return paceOf(minutes, base);
}

/// Estimates the time left of [c] at [now] with [jobs] runs of the tool at
/// once. [pace] is this computer's minutes for a minute of
/// [overlayMinutesOf], null before an overlay is made. An overlay in work has
/// left the larger part of its steps and of its time since its slicing
/// started, at most 95 % of it. A slow step counts down and then holds.
Duration? estimateLeft(
  SetupConversion c,
  double? pace,
  DateTime now, {
  int jobs = 1,
}) {
  final f = pace ?? 1;
  double left(SetupPart p, double base) {
    if (p.isDone) return 0;
    final whole = f * base;
    // A staged slice has its putting in place left.
    if (p.state == ConvertState.waiting) return whole * (1 - p.progress);
    if (p.state != ConvertState.converting) return whole;
    var part = p.progress;
    if (p.begun case final b?) {
      part = max(part, now.difference(b).inSeconds / 60 / whole);
    }
    return whole * (1 - min(part, 0.95));
  }

  final options = c.madeOptions;
  double balanceLeft(int season) {
    final b = c.balances[season];
    if (b == null || b.isDone) return 0;
    final whole = f * balanceMinutesOf(season, options: options);
    if (b.state != ConvertState.converting) return whole;
    return whole * (1 - min(b.progress, 0.95));
  }

  final runs = runsOf(c.episodes);
  final balances = [
    for (final season in declaredSeasons())
      if (balanceLeft(season) > 0) season,
  ];
  if (runs.isEmpty && balances.isEmpty) return null;
  final firsts = {
    for (final r in runs)
      if (r.first) r.season,
  };
  // The minutes from now to the end of each season's last run, and to the
  // end of each new season's first episode, which its other runs wait for.
  final seasonEnd = <int, double>{}, ready = <int, double>{};
  void ends(int season, double at) =>
      seasonEnd[season] = max(seasonEnd[season] ?? 0, at);
  final tasks = <double>[];
  final waiting = <_Run>[];
  // The share of an overlay's minutes that its slice and cook take, which a
  // stage beside a new season does.
  final stage = stepStart[ConvertStep.saved]!;
  for (final r in runs) {
    final m = r.parts.fold(0.0, (a, p) => a + left(p.part, p.base));
    final own = r.parts.first;
    final staged =
        r.own &&
        own.part.state == ConvertState.waiting &&
        own.part.progress > 0;
    final inWork = r.parts.any((p) => p.part.state == ConvertState.converting);
    if (jobs > 1 && inWork && !r.first && firsts.contains(r.season)) {
      // A stage in work: its task ends with the slice, and the rest waits.
      final take = (1 - stage) * f * own.base;
      final slice = max(0.0, left(own.part, own.base) - take);
      tasks.add(slice);
      waiting.add(_Run(r.season, false, m - slice, 0, stagedAt: slice));
    } else if (jobs > 1 && inWork) {
      tasks.add(m);
      ends(r.season, m);
      if (r.first) ready[r.season] = m;
    } else {
      waiting.add(
        _Run(
          r.season,
          r.first,
          m,
          r.own && !r.first ? stage * f * own.base : 0,
          stagedAt: staged ? 0 : null,
        ),
      );
    }
  }
  while (tasks.length < max(jobs, 1)) {
    tasks.add(0);
  }
  // A free task takes the first waiting run that can start then. Else it
  // stages the slice of a new season's episode while the stages left room,
  // else it takes the run that can start first. A season's runs wait for
  // its first episode and a staged one for its stage too.
  double readyAt(_Run w) => max(
    w.first || !firsts.contains(w.season)
        ? 0
        : ready[w.season] ?? double.infinity,
    w.stagedAt ?? 0,
  );
  bool lateAt(int season, double t) =>
      firsts.contains(season) && (ready[season] ?? double.infinity) > t;
  while (waiting.isNotEmpty) {
    var i = 0;
    for (var k = 1; k < tasks.length; k++) {
      if (tasks[k] < tasks[i]) i = k;
    }
    final free = tasks[i];
    var pick = waiting.indexWhere((w) => readyAt(w) <= free);
    if (pick < 0 && jobs > 1) {
      final building = firsts.where((s) => lateAt(s, free)).length;
      final held = waiting
          .where((w) => w.stagedAt != null && lateAt(w.season, free))
          .length;
      final s = waiting.indexWhere(
        (w) => w.slice > 0 && w.stagedAt == null && lateAt(w.season, free),
      );
      if (s >= 0 && held < jobs - building) {
        final w = waiting[s];
        tasks[i] = free + w.slice;
        waiting[s] = _Run(
          w.season,
          false,
          w.m - w.slice,
          0,
          stagedAt: tasks[i],
        );
        continue;
      }
    }
    if (pick < 0) {
      pick = 0;
      for (var k = 1; k < waiting.length; k++) {
        if (readyAt(waiting[k]) < readyAt(waiting[pick])) pick = k;
      }
    }
    final w = waiting.removeAt(pick);
    tasks[i] = max(free, readyAt(w)) + w.m;
    ends(w.season, tasks[i]);
    if (w.first) ready[w.season] = tasks[i];
  }
  final runsEnd = tasks.fold(0.0, max);
  // With one task the tool balances a season before the next season's
  // runs, else beside them. The balances run one after another.
  var chain = 0.0;
  for (final season in balances) {
    chain = jobs <= 1
        ? chain + balanceLeft(season)
        : max(seasonEnd[season] ?? 0, chain) + balanceLeft(season);
  }
  final minutes = jobs <= 1 ? runsEnd + chain : max(runsEnd, chain);
  return Duration(seconds: (minutes * 60).round());
}

/// A run of the tool that waits for a task in [estimateLeft], with its
/// minutes left [m], the minutes of a stage of its slice [slice], 0 for a
/// run that does not stage, and the time that its stage ends, null before
/// its stage.
final class _Run {
  _Run(this.season, this.first, this.m, this.slice, {this.stagedAt});
  final int season;
  final bool first;
  final double m, slice;
  final double? stagedAt;
}
