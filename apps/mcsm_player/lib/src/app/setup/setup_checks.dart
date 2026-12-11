// The checks of the made game folder on the Ready tab: each season's
// episodes read through the lookup, their cooked scenes of the current cook
// version, every overlay of the player's format and the first scene of each
// season played for five seconds.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show CheckState;
import 'package:prismarine_frame/prismarine_frame.dart' show cookVersion;

import 'setup_data.dart';

/// The result of one check with the first fault it found, for the log.
typedef CheckOutcome = ({CheckState state, String? fault});

const _passed = (state: CheckState.passed, fault: null);

CheckOutcome _failed(String fault) => (state: CheckState.failed, fault: fault);

/// The episode overlays of [season] in the game folder [game], each
/// episode's overlays of its options after it, by name.
List<String> episodeOverlays(String game, int season) {
  if (!Directory(game).existsSync()) return const [];
  return [
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (setupOverlayOf(baseNameOf(d.path)) case (
        :final episode,
        option: _,
      ) when seasonEpisodes(season).contains(episode))
        baseNameOf(d.path),
  ]..sort();
}

/// The records that every episode's cook writes.
const cookedRecords = ['agents', 'symbols', 'branches', 'schedule'];

/// Each episode of [season] reads through the lookup: its manifest, its
/// asset list and its cooked records.
CheckOutcome checkSeasonOpens(String game, int season) {
  final episodes = episodeOverlays(game, season);
  if (episodes.isEmpty) return _failed('no episode of season $season');
  for (final e in episodes) {
    final slice = '$game/$e';
    try {
      final m = sliceGameFile(slice, 'manifest.json');
      if (m == null) return _failed('$e: no manifest.json');
      jsonDecode(m.readAsString());
      if (sliceGameFile(slice, assetsFile) == null) {
        return _failed('$e: no $assetsFile');
      }
      for (final r in cookedRecords) {
        final f = sliceGameFile(slice, 'cooked/$r.json');
        if (f == null) return _failed('$e: no cooked/$r.json');
        jsonDecode(f.readAsString());
      }
    } on Object catch (x) {
      return _failed('$e: $x');
    }
  }
  return _passed;
}

/// Every cooked scene of every episode has the cook version of this player.
CheckOutcome checkCookedCurrent(String game) {
  for (final season in declaredSeasons()) {
    for (final e in episodeOverlays(game, season)) {
      for (final c in [
        for (final d in ownStack('$game/$e')) ...overlayEntries(d, 'cooked'),
      ]) {
        if (c.file != null) continue;
        final f = [
          for (final d in ownStack('$game/$e'))
            ?overlayGameFile(d, '${c.rel}/cooked.json'),
        ].firstOrNull;
        if (f == null) continue;
        try {
          final j = jsonDecode(f.readAsString());
          final v = j is Map ? j['version'] : null;
          if (v != cookVersion) {
            return _failed('$e: ${c.rel} cooked by version $v');
          }
        } on Object catch (x) {
          return _failed('$e: ${c.rel}: $x');
        }
      }
    }
  }
  return _passed;
}

/// Every overlay of the game folder is of a format that this player reads
/// and was made over the files beneath it.
CheckOutcome checkFormats(String game) {
  if (!Directory(game).existsSync()) return _failed('no game folder');
  for (final d in listSlashed(Directory(game)).whereType<Directory>()) {
    final name = baseNameOf(d.path);
    final meta = SliceOverlays.metadataOf(d.path);
    if (meta == null || name.contains('.')) continue;
    final fit = overlayFit(meta);
    if (fit != OverlayFit.readable) return _failed('$name: ${fit.name}');
    if (!madeOverBeneath(game, name, meta)) return _failed('$name: foreign');
  }
  return _passed;
}

/// The first episode of each of [seasons] started as a new game and played
/// for [seconds] of game time with no error.
CheckOutcome checkFirstScenes(
  String game,
  List<int> seasons, {
  double seconds = 5,
}) {
  for (final season in seasons) {
    final first = episodeOverlays(
      game,
      season,
    ).where((e) => setupOverlayOf(e)?.option == null).firstOrNull;
    if (first == null) return _failed('no episode of season $season');
    try {
      final g = GameSession('$game/$first', timeSeed: fixedTimeSeed);
      try {
        g.bootEpisode(g.bootEpisodeSet);
        for (var t = 0; t < seconds * 30; t++) {
          g.tick(1 / 30);
        }
      } finally {
        g.dispose();
      }
    } on Object catch (x) {
      return _failed('$first: $x');
    }
  }
  return _passed;
}

/// The size of [season]'s overlays in [game], the season's own and its
/// episodes', in bytes.
int seasonSize(String game, int season) {
  var n = 0;
  // The bases of the episodes hold most of their files.
  for (final o in {
    seasonIdOf(season),
    ...seasonEpisodes(season),
    ...episodeOverlays(game, season),
  }) {
    final d = Directory('$game/$o');
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      n += f.lengthSync();
    }
  }
  return n;
}

/// The size of each of [seasons] in [game] ([seasonSize]), read on a
/// worker isolate.
Future<Map<int, int>> measureSeasons(String game, List<int> seasons) =>
    Isolate.run(() => {for (final s in seasons) s: seasonSize(game, s)});

/// Runs the fast checks of [game] for [seasons] on a worker isolate, each
/// result given to [onResult] as it comes, with the first fault to [log].
Future<void> runFastChecks(
  String game,
  List<int> seasons, {
  required void Function(ReadyCheck check, CheckState state) onResult,
  void Function(String)? log,
}) async {
  final checks = <(ReadyCheck, CheckOutcome Function())>[
    for (final season in seasons)
      (ReadyCheck.season(season), () => checkSeasonOpens(game, season)),
    (ReadyCheck.current, () => checkCookedCurrent(game)),
    (ReadyCheck.format, () => checkFormats(game)),
    (ReadyCheck.firstScenes, () => checkFirstScenes(game, seasons)),
  ];
  for (final (check, run) in checks) {
    final r = await Isolate.run(run);
    if (r.fault case final f?) log?.call('setup: ${check.label}: $f');
    onResult(check, r.state);
  }
}
