// The setup's state as plain data, with the installs of both seasons, the game
// folder's choices, the conversion and the checks of the made folder. The
// pages of the setup and Settings, Game draw from it.
import 'package:flutter/foundation.dart';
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
int episodeCountOf(int season) => GameProfile.bySeason('s$season').episodeCount;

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

/// The steps of an episode's conversion in their order.
enum ConvertStep { read, story, graphics, saved, checked }

/// An episode of the conversion with its overlay, such as `ep201`, its state,
/// the step in work and that step's progress from 0 to 1.
@immutable
final class SetupEpisode {
  const SetupEpisode(
    this.overlay, {
    this.state = ConvertState.waiting,
    this.step = ConvertStep.read,
    this.progress = 0,
    this.done = 0,
    this.total = 0,
    this.message,
    bool? playable,
  }) : playable = playable ?? state == ConvertState.done;

  final String overlay;
  final ConvertState state;
  final ConvertStep step;

  /// The part of the episode done, from 0 to 1.
  final double progress;

  /// The items of [step] done out of [total], such as the programs of the
  /// graphics step. A [total] of 0 has no count.
  final int done, total;

  /// The plain words of a stop, with the fix.
  final String? message;

  /// The episode's overlay is made, while its female Jesse's may still be
  /// converting.
  final bool playable;

  int get season => int.parse(overlay.substring(2, 3));
  int get number => int.parse(overlay.substring(3));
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
    this.running = false,
    this.paused = false,
  });

  final List<SetupEpisode> episodes;

  /// The menu's sounds of the setup's look, converted before the episodes.
  final ConvertState sounds;
  final int soundsDone, soundsTotal;

  /// The season that the menu's sounds come from.
  final int soundsSeason;

  final Duration spent;

  /// The estimate of the time left, null before it has one.
  final Duration? left;

  /// The tool runs. A conversion neither running nor paused has not
  /// started, or has stopped on an episode.
  final bool running, paused;

  /// The minutes that an episode of each season takes to convert, from the
  /// whole game's 8.5 hours and S1's 80 minutes on a Ryzen 7 5800X
  /// [production design, "The player today"].
  static const episodeMinutes = {1: 10, 2: 86};

  /// The part of the conversion done, from 0 to 1, each episode weighed by
  /// its season's time.
  double get progress {
    var all = 0.0, done = 0.0;
    for (final e in episodes) {
      final w = episodeMinutes[e.season]!.toDouble();
      all += w;
      done += w * e.progress;
    }
    return all == 0 ? 0 : done / all;
  }

  bool get started => running || paused || episodes.any((e) => e.progress > 0);

  /// The episodes of [season] are all done.
  bool seasonDone(int season) {
    final of = episodes.where((e) => e.season == season);
    return of.isNotEmpty && of.every((e) => e.state == ConvertState.done);
  }

  /// The seasons whose first episode is done, which the menu plays.
  List<int> get playable => [
    for (final s in const [1, 2])
      if (episodes.any((e) => e.season == s && e.number == 1 && e.playable)) s,
  ];

  /// Every episode is done.
  bool get finished =>
      episodes.isNotEmpty &&
      episodes.every((e) => e.state == ConvertState.done);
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
