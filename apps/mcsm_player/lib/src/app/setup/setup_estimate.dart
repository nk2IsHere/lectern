// The setup's estimates of the most space that a conversion needs and of
// the time that it has left. Both follow the order of `mcsm game update`
// (`GameUpdateCommand`, `runEach`). One run of the tool makes a new
// season from its first episode, and one run per episode makes the
// episode's overlay and then the overlays of its options, such as the
// female Jesse's. With one Parallel Task
// the new seasons come first and then the episodes. With more, as many runs
// go at once as the Parallel Tasks: the new seasons' runs first, and each
// season's other runs as soon as its own first episode is made.
// A season is balanced once its overlays are made, beside the runs of the
// other season. The balances run one after another.
import 'dart:io';
import 'dart:math';

import 'setup_data.dart';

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
/// yet, each with its minutes of [overlayMinutesOf].
typedef ConvertRun = ({
  int season,
  bool first,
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
      rest.add((season: e.season, first: false, parts: parts));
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
    for (final season in firsts) {
      final others = made - _seasonMade(episodes, season);
      final first = episodeBytesOf(season);
      for (final other in firsts) {
        if (other == season) continue;
        final beside = runs.where((r) => r.season == other && !r.first);
        build = max(
          build,
          others +
              first +
              seasonEstimate(season).buildBytes! +
              min(jobs - 1, beside.length) *
                  seasonEstimate(other).stagingBytes! -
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
  // The minutes from now to the end of each season's last run, and to the
  // end of each new season's first episode, which its other runs wait for.
  final seasonEnd = <int, double>{}, ready = <int, double>{};
  void ends(int season, double at) =>
      seasonEnd[season] = max(seasonEnd[season] ?? 0, at);
  final tasks = <double>[];
  final waiting = <({int season, bool first, double m})>[];
  for (final r in runs) {
    final m = r.parts.fold(0.0, (a, p) => a + left(p.part, p.base));
    if (jobs > 1 &&
        r.parts.any((p) => p.part.state == ConvertState.converting)) {
      tasks.add(m);
      ends(r.season, m);
      if (r.first) ready[r.season] = m;
    } else {
      waiting.add((season: r.season, first: r.first, m: m));
    }
  }
  final firsts = {
    for (final r in runs)
      if (r.first) r.season,
  };
  while (tasks.length < max(jobs, 1)) {
    tasks.add(0);
  }
  // A free task takes the first waiting run that can start then, else the
  // one that can start first. A season's runs wait for its first episode.
  double readyAt(({int season, bool first, double m}) w) =>
      w.first || !firsts.contains(w.season)
      ? 0
      : ready[w.season] ?? double.infinity;
  while (waiting.isNotEmpty) {
    var i = 0;
    for (var k = 1; k < tasks.length; k++) {
      if (tasks[k] < tasks[i]) i = k;
    }
    final free = tasks[i];
    var pick = waiting.indexWhere((w) => readyAt(w) <= free);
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
