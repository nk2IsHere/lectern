// The setup's state as plain data, with the installs of both seasons, the game
// folder's choices, the conversion and the checks of the made folder. The
// pages of the setup and Settings, Game draw from it.
import 'package:flutter/foundation.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;
import 'package:mcsm_setup/mcsm_setup.dart';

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

/// The episodes of season [season] (1, 2).
int episodeCountOf(int season) =>
    gameDeclarations().episodesOf('s$season').length;

/// The minutes that one run of the tool takes for an overlay of each
/// season, for the male and the female Jesse, the means of a first
/// conversion of both seasons with 4 Parallel Tasks on the workstation's
/// Ryzen 7 5800X of 16 threads [player, "Space and time estimates"]. The
/// new seasons' first episodes are not in the means. A female Jesse's
/// overlay takes most of its textures from its episode's.
const overlayMinutes = {
  1: (male: 4.6, female: 4.1),
  2: (male: 21.2, female: 14.1),
};

/// The minutes of each new season's first episode, made side by side with
/// the other season's with half the processors each, in the same
/// conversion.
const firstMinutes = {1: 4.8, 2: 12.6};

/// The minutes of an overlay of [season], of its first episode that makes
/// the season with [first] and of the female Jesse with [female].
double overlayMinutesOf(int season, {bool first = false, bool female = false}) {
  if (first) return firstMinutes[season]!;
  final m = overlayMinutes[season]!;
  return female ? m.female : m.male;
}

/// The minutes of each season's balance once its episodes are made, for
/// the male Jesse alone and for both Jesses, the episodes' records that it
/// cooks again included, on the workstation's hard disk [player, "Space and
/// time estimates"]. Both Jesses' are from the first conversion that the tests
/// replay, S1's beside S2's runs. The male Jesse's are the earlier balances
/// of the male Jesse alone scaled by the same change.
const balanceMinutes = {
  1: (male: 12.7, female: 18.6),
  2: (male: 3.2, female: 7.6),
};

/// The minutes of [season]'s balance with or without [female] Jesse.
double balanceMinutesOf(int season, {required bool female}) {
  final m = balanceMinutes[season]!;
  return female ? m.female : m.male;
}

/// The seasons that the conversion makes.
enum SetupSeasons {
  both('Both'),
  one('One'),
  two('Two');

  const SetupSeasons(this.label);

  final String label;

  bool has(int season) => this == both || index == season;
}

/// The state of an episode, or of the menu's sounds, in the conversion.
enum ConvertState { waiting, converting, done, stopped }

/// The steps of an overlay's conversion in their order.
enum ConvertStep { read, story, graphics, saved }

/// One Jesse's overlay of an episode in the conversion, such as `ep201` or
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
/// of its male Jesse, which is the episode's own overlay, and the part of its
/// female Jesse, null without female Jesse.
@immutable
final class SetupEpisode {
  const SetupEpisode(
    this.overlay, {
    this.male = const SetupPart(),
    this.female,
    this.message,
  });

  /// An episode whose overlays are all made.
  const SetupEpisode.made(this.overlay, {bool female = false})
    : male = SetupPart.made,
      female = female ? SetupPart.made : null,
      message = null;

  final String overlay;
  final SetupPart male;
  final SetupPart? female;

  /// The plain words of a stop, with the fix.
  final String? message;

  /// The parts of the episode, its male Jesse's first.
  List<SetupPart> get parts => [male, ?female];

  /// The state of the whole episode, done once each Jesse's overlay is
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

  /// The part in work or stopped, the male Jesse's before the female
  /// Jesse's.
  SetupPart? get active => parts
      .where(
        (x) =>
            x.state == ConvertState.converting ||
            x.state == ConvertState.stopped,
      )
      .firstOrNull;

  /// The episode's overlay is made, while its female Jesse's may still
  /// wait or convert.
  bool get playable => male.isDone;

  /// The part of the episode done, from 0 to 1. Each Jesse's overlay weighs
  /// the same.
  double get progress =>
      female == null ? male.progress : (male.progress + female!.progress) / 2;

  int get season => int.parse(overlay.substring(2, 3));
  int get number => int.parse(overlay.substring(3));

  SetupEpisode copyWith({
    SetupPart? male,
    SetupPart? female,
    String? message,
  }) => SetupEpisode(
    overlay,
    male: male ?? this.male,
    female: female ?? this.female,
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
      final w =
          overlayMinutesOf(e.season, first: e.number == 1) +
          (e.female == null ? 0 : overlayMinutesOf(e.season, female: true));
      all += done ? w * e.progress : w;
    }
    final female = episodes.any((e) => e.female != null);
    for (final MapEntry(:key, :value) in balances.entries) {
      final w = balanceMinutesOf(key, female: female);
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
    for (final s in const [1, 2])
      if (episodes.any((e) => e.season == s && e.number == 1 && e.playable)) s,
  ];

  /// The overlays made, the female Jesse's included.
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

/// The checks of the made folder on the Ready tab, in their order.
enum ReadyCheck {
  seasonOne('Season One opens'),
  seasonTwo('Season Two opens'),
  current('The files are up to date'),
  format('Fits this version of Lectern'),
  firstScenes('The first scenes play'),
  full('Full Check of every file');

  const ReadyCheck(this.label);

  final String label;
}

/// The setup's whole state.
@immutable
final class SetupState {
  const SetupState({
    this.installs = const {},
    this.searching = false,
    this.folder = '',
    this.freeBytes,
    this.seasons = SetupSeasons.both,
    this.female = true,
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
  final bool female;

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
    for (final s in const [1, 2])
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
    bool? female,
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
    female: female ?? this.female,
    tasks: tasks ?? this.tasks,
    cores: cores ?? this.cores,
    freeMemoryGb: freeMemoryGb ?? this.freeMemoryGb,
    conversion: conversion ?? this.conversion,
    checks: checks ?? this.checks,
    seasonBytes: seasonBytes ?? this.seasonBytes,
    fullChecking: fullChecking ?? this.fullChecking,
  );
}
