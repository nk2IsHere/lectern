// The setup's state as plain data, with the installs of both seasons, the game
// folder's choices, the conversion and the checks of the made folder. The
// pages of the setup and Settings, Game draw from it.
import 'package:flutter/foundation.dart';
import 'package:mcsm_setup/mcsm_setup.dart';

import 'setup_declared.dart';

export 'setup_declared.dart';

/// A season's install as the Games tab shows it. [report] holds the checks
/// of the install in use and [found] every install of the season that the
/// search found.
@immutable
final class SetupInstall {
  const SetupInstall({this.report, this.store, this.found = const []});

  /// The checks of the install in use, null while none is found.
  final InstallReport? report;

  /// The store that the install in use came from, null for a chosen folder.
  final Store? store;

  /// The installs of the season that the search found, in its order.
  final List<InstallCandidate> found;

  bool get usable => report?.usable ?? false;
}

/// The minutes that one run of the tool takes for an overlay of [season]
/// ([overlayMinutes] of `estimates.yml`), of its first episode that makes
/// the season with [first] and of the overlay of [option] with an option.
double overlayMinutesOf(int season, {bool first = false, String? option}) {
  if (first) return seasonEstimate(season).firstMinutes!;
  return optionEstimate(season, option).overlayMinutes!;
}

/// The minutes of [season]'s balance with the overlays of the options
/// [options] made beside the episodes' own.
double balanceMinutesOf(int season, {Iterable<String> options = const []}) =>
    optionEstimate(season, options.lastOrNull).balanceMinutes!;

/// The seasons that the conversion makes.
@immutable
final class SetupSeasons {
  const SetupSeasons._(this.season);

  /// Every declared season.
  static const all = SetupSeasons._(0);

  /// The declared season [season] alone.
  factory SetupSeasons.only(int season) => SetupSeasons._(season);

  /// The season by its place, 0 for every season.
  final int season;

  /// The choices of the setup: every season, then each season alone.
  static List<SetupSeasons> get values => [
    all,
    for (final s in declaredSeasons()) SetupSeasons._(s),
  ];

  /// The choice's place in [values].
  int get index => season;

  /// The choice in words: Both or All, else the last word of the season's
  /// label, such as One for Season One.
  String get label => season == 0
      ? (declaredSeasons().length == 2 ? 'Both' : 'All')
      : seasonName(season).split(' ').last;

  /// The choice as the setup's record keeps it: `both` or the season's id.
  String get name => season == 0 ? 'both' : seasonIdOf(season);

  /// The choice that the record [name] keeps, or null. The records of 0.3
  /// keep the first and the second season as `one` and `two`.
  static SetupSeasons? byName(Object? name) => switch (name) {
    'both' => all,
    'one' => const SetupSeasons._(1),
    'two' => const SetupSeasons._(2),
    final String id when seasonOfId(id) != 0 => SetupSeasons._(seasonOfId(id)),
    _ => null,
  };

  bool has(int s) => season == 0 || season == s;

  @override
  bool operator ==(Object other) =>
      other is SetupSeasons && other.season == season;

  @override
  int get hashCode => season.hashCode;
}

/// The state of an episode, or of the menu's sounds, in the conversion.
enum ConvertState { waiting, converting, done, stopped }

/// The steps of an overlay's conversion in their order.
enum ConvertStep { read, story, graphics, saved }

/// One overlay of an episode in the conversion, such as `ep201` or
/// `ep201_female`, with its state, the step in work and the overlay's part
/// done.
@immutable
final class SetupPart {
  const SetupPart({
    this.state = ConvertState.waiting,
    this.step = ConvertStep.read,
    this.progress = 0,
    this.done = 0,
    this.total = 0,
    this.since,
    this.begun,
  });

  /// An overlay that the tool made.
  static const made = SetupPart(
    state: ConvertState.done,
    step: ConvertStep.saved,
    progress: 1,
  );

  final ConvertState state;
  final ConvertStep step;

  /// The part of the overlay done, from 0 to 1.
  final double progress;

  /// The items of [step] done out of [total], such as the scenes of the
  /// graphics step. A [total] of 0 has no count.
  final int done, total;

  /// The time that [step] started at, null when unknown.
  final DateTime? since;

  /// The time that the overlay's slicing started at in this run of the
  /// tool, null when the run took it up at a later step.
  final DateTime? begun;

  bool get isDone => state == ConvertState.done;
}

/// An episode of the conversion with its overlay, such as `ep201`, the part
/// of the episode's own overlay and the parts of the overlays of the
/// options that the conversion makes beside it, by option.
@immutable
final class SetupEpisode {
  const SetupEpisode(
    this.overlay, {
    this.base = const SetupPart(),
    this.options = const {},
    this.message,
  });

  /// An episode whose overlays are all made, those of [options] included.
  SetupEpisode.made(this.overlay, {Iterable<String> options = const []})
    : base = SetupPart.made,
      options = {for (final o in options) o: SetupPart.made},
      message = null;

  final String overlay;
  final SetupPart base;
  final Map<String, SetupPart> options;

  /// The plain words of a stop, with the fix.
  final String? message;

  /// The parts of the episode, its own overlay's first.
  List<SetupPart> get parts => [base, ...options.values];

  /// The state of the whole episode, done once each of its overlays is
  /// made, converting while one of them is in work.
  ConvertState get state {
    final p = parts;
    if (p.every((x) => x.isDone)) return ConvertState.done;
    if (p.any((x) => x.state == ConvertState.stopped)) {
      return ConvertState.stopped;
    }
    if (p.any((x) => x.state == ConvertState.converting)) {
      return ConvertState.converting;
    }
    return ConvertState.waiting;
  }

  /// The part in work or stopped, the episode's own before its options'.
  SetupPart? get active => parts
      .where(
        (x) =>
            x.state == ConvertState.converting ||
            x.state == ConvertState.stopped,
      )
      .firstOrNull;

  /// The episode's own overlay is made, while its options' may still wait
  /// or convert.
  bool get playable => base.isDone;

  /// The part of the episode done, from 0 to 1. Each overlay weighs the
  /// same.
  double get progress {
    final p = parts;
    return p.fold(0.0, (a, x) => a + x.progress) / p.length;
  }

  int get season => episodePlace(overlay).season;
  int get number => episodePlace(overlay).number;

  SetupEpisode copyWith({
    SetupPart? base,
    Map<String, SetupPart>? options,
    String? message,
  }) => SetupEpisode(
    overlay,
    base: base ?? this.base,
    options: options ?? this.options,
    message: message ?? this.message,
  );
}

/// The conversion of the whole game.
@immutable
final class SetupConversion {
  const SetupConversion({
    this.episodes = const [],
    this.sounds = ConvertState.waiting,
    this.soundsDone = 0,
    this.soundsTotal = 3,
    this.soundsSeason = 2,
    this.spent = Duration.zero,
    this.left,
    this.measured = false,
    this.at,
    this.running = false,
    this.paused = false,
    this.balances = const {},
    this.holding,
    this.balanceStop,
  });

  final List<SetupEpisode> episodes;

  /// The balance of each season by 1 and 2, which moves the files that its
  /// episodes share into the season once they are all made. Its step is
  /// not used.
  final Map<int, SetupPart> balances;

  /// The season whose balance waits for its episode in play to end, null
  /// when none waits.
  final int? holding;

  /// The plain words of a balance's stop, with the fix.
  final String? balanceStop;

  /// The menu's sounds of the setup's look, converted before the episodes.
  final ConvertState sounds;
  final int soundsDone, soundsTotal;

  /// The season that the menu's sounds come from.
  final int soundsSeason;

  final Duration spent;

  /// The estimate of the time left, null before it has one.
  final Duration? left;

  /// The estimate follows this computer's pace. Before an overlay is made
  /// it is the time of the computer that the measured times come from.
  final bool measured;

  /// The time of this state, which the time spent in a step is counted to.
  final DateTime? at;

  /// The tool runs. A conversion neither running nor paused has not
  /// started, or has stopped on an episode.
  final bool running, paused;

  /// The minutes of the episodes' overlays at [overlayMinutesOf] and of
  /// the seasons' balances at [balanceMinutes], all of them or only the
  /// parts done.
  double minutes({bool done = false}) {
    var all = 0.0;
    for (final e in episodes) {
      var w = overlayMinutesOf(e.season, first: e.number == 1);
      for (final o in e.options.keys) {
        w += overlayMinutesOf(e.season, option: o);
      }
      all += done ? w * e.progress : w;
    }
    final made = madeOptions;
    for (final MapEntry(:key, :value) in balances.entries) {
      final w = balanceMinutesOf(key, options: made);
      all += done ? w * value.progress : w;
    }
    return all;
  }

  /// The part of the conversion done, from 0 to 1, each overlay weighed by
  /// its time.
  double get progress {
    final all = minutes();
    return all == 0 ? 0 : minutes(done: true) / all;
  }

  bool get started => running || paused || episodes.any((e) => e.progress > 0);

  /// The episodes of [season] are all done.
  bool seasonDone(int season) {
    final of = episodes.where((e) => e.season == season);
    return of.isNotEmpty && of.every((e) => e.state == ConvertState.done);
  }

  /// The episodes of [season] are all done and the season is balanced.
  bool seasonReady(int season) =>
      seasonDone(season) && (balances[season]?.isDone ?? true);

  /// The seasons whose first episode is done, which the menu plays.
  List<int> get playable => [
    for (final s in declaredSeasons())
      if (episodes.any((e) => e.season == s && e.number == 1 && e.playable)) s,
  ];

  /// The options whose overlays the conversion makes beside the episodes'
  /// own, in the order of the declarations.
  List<String> get madeOptions => [
    for (final o in setupOptions())
      if (episodes.any((e) => e.options.containsKey(o.option))) o.option,
  ];

  /// The overlays made, the options' included.
  int get made => [
    for (final e in episodes)
      for (final p in e.parts)
        if (p.isDone) p,
  ].length;

  /// Every episode is done and every season balanced.
  bool get finished =>
      episodes.isNotEmpty &&
      episodes.every((e) => e.state == ConvertState.done) &&
      balances.values.every((b) => b.isDone);
}

/// A check of the made folder on the Ready tab: a season opens, then the
/// checks of the whole folder.
@immutable
final class ReadyCheck {
  const ReadyCheck._(this.id, this._label, {this.season = 0});

  /// The episodes of the season [season] open.
  factory ReadyCheck.season(int season) => ReadyCheck._(
    seasonIdOf(season),
    '${seasonName(season)} opens',
    season: season,
  );

  static const current = ReadyCheck._('current', 'The files are up to date');
  static const format = ReadyCheck._('format', 'Fits this version of Lectern');
  static const firstScenes = ReadyCheck._(
    'firstScenes',
    'The first scenes play',
  );
  static const full = ReadyCheck._('full', 'Full Check of every file');

  /// The checks in their order: each declared season's, then the others.
  static List<ReadyCheck> get values => [
    for (final s in declaredSeasons()) ReadyCheck.season(s),
    current,
    format,
    firstScenes,
    full,
  ];

  final String id;
  final String _label;

  /// The season that the check opens, 0 for a check of the whole folder.
  final int season;

  String get label => _label;

  @override
  bool operator ==(Object other) => other is ReadyCheck && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The setup's whole state.
@immutable
final class SetupState {
  const SetupState({
    this.installs = const {},
    this.searching = false,
    this.folder = '',
    this.freeBytes,
    this.seasons = SetupSeasons.all,
    this.options,
    this.tasks = 0,
    this.cores = 0,
    this.freeMemoryGb = 0,
    this.conversion = const SetupConversion(),
    this.checks = const {},
    this.seasonBytes = const {},
    this.fullChecking = false,
  });

  /// The install of each season, by 1 and 2.
  final Map<int, SetupInstall> installs;

  /// The search for the installs runs.
  final bool searching;

  /// The game folder and the free space of its disk, null when unknown.
  final String folder;
  final int? freeBytes;

  final SetupSeasons seasons;

  /// The options whose overlays the conversion makes beside each episode's
  /// own ([setupOptions]), by default those of [defaultSetupOptions].
  final Set<String>? options;

  /// [options], or the default ones.
  Set<String> get chosenOptions => options ?? defaultSetupOptions();

  /// The parallel tasks, 0 for Auto, with the cores and the free memory
  /// that Auto is taken from.
  final int tasks, cores, freeMemoryGb;

  final SetupConversion conversion;

  /// The result of each check of the made folder that ran.
  final Map<ReadyCheck, CheckState> checks;

  /// The size of each season's converted episodes, by 1 and 2.
  final Map<int, int> seasonBytes;

  /// The full check of every file runs.
  final bool fullChecking;

  /// The seasons whose install the slicer can use.
  List<int> get usable => [
    for (final s in declaredSeasons())
      if (installs[s]?.usable ?? false) s,
  ];

  /// The seasons that the conversion makes, the chosen ones of [usable].
  List<int> get chosen => [
    for (final s in usable)
      if (usable.length == 1 || seasons.has(s)) s,
  ];

  /// The runs of the tool at once that the conversion uses, [tasks] or
  /// [autoTasks] for Auto.
  int get jobs => tasks == 0 ? autoTasks : tasks;

  /// The parallel tasks that Auto uses, as the tool's `--jobs` takes them
  /// by default (game_jobs.dart): one per core but one, and one per 2 GB of
  /// the free memory after 2 GB for the system, from 1 to 16.
  int get autoTasks {
    final byCores = cores - 1, byMemory = (freeMemoryGb - 2) ~/ 2;
    final n = byCores < byMemory ? byCores : byMemory;
    return n < 1 ? 1 : (n > 16 ? 16 : n);
  }

  SetupState copyWith({
    Map<int, SetupInstall>? installs,
    bool? searching,
    String? folder,
    int? freeBytes,
    SetupSeasons? seasons,
    Set<String>? options,
    int? tasks,
    int? cores,
    int? freeMemoryGb,
    SetupConversion? conversion,
    Map<ReadyCheck, CheckState>? checks,
    Map<int, int>? seasonBytes,
    bool? fullChecking,
  }) => SetupState(
    installs: installs ?? this.installs,
    searching: searching ?? this.searching,
    folder: folder ?? this.folder,
    freeBytes: freeBytes ?? this.freeBytes,
    seasons: seasons ?? this.seasons,
    options: options ?? this.options,
    tasks: tasks ?? this.tasks,
    cores: cores ?? this.cores,
    freeMemoryGb: freeMemoryGb ?? this.freeMemoryGb,
    conversion: conversion ?? this.conversion,
    checks: checks ?? this.checks,
    seasonBytes: seasonBytes ?? this.seasonBytes,
    fullChecking: fullChecking ?? this.fullChecking,
  );
}
