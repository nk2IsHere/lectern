// `mcsm game update`: the game folder brought up to date from the installs
// (the player-as-app spec in docs/superpowers/specs, track D; the player's
// prismarine.yaml runs it as its `game` step). A season without a folder is
// made whole, an episode whose slicer code changed is made again, and an
// episode's cooked records follow its records.

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../cook/cook_agents.dart';
import '../cook/cook_branches.dart';
import '../cook/cook_schedule.dart';
import '../cook/cook_symbols.dart';
import 'game_folder.dart';
import 'game_metadata.dart';
import 'game_remake.dart';

/// One slice of the game folder and how the slicer makes it: the season,
/// the slice's name, and the arguments of `mcsm slice` after the install.
typedef GameSlice = ({String season, String name, List<String> args});

/// Runs `mcsm <args>` (the slice and cook commands) and returns its code.
typedef Slicer = Future<int> Function(List<String> args);

/// The cooked records an episode's own files make, by name in `cooked/`.
const cookedNames = ['agents', 'symbols', 'branches', 'schedule'];

/// [s] sliced whole from [installs] into [staging], its records cooked,
/// then its scenes and programs; the slice's folder, or null when a step
/// failed. The records go first: a scene's cook lists `cooked/agents.json`
/// among its inputs, so a scene cooked before the records is stale at the
/// next cook and its stamp differs from an episode cooked again.
Future<String?> makeSlice(
  GameSlice s, {
  required String installs,
  required String staging,
  required Slicer runSlicer,
  required void Function(String) progress,
}) async {
  final made = '$staging/slices/${s.name}';
  if (Directory(made).existsSync()) Directory(made).deleteSync(recursive: true);
  progress('${s.name} slicing');
  if (await runSlicer([
        'slice',
        '$installs/${s.season}',
        ...s.args,
        '--out=$staging',
      ]) !=
      0) {
    return null;
  }
  progress('${s.name} cooking');
  if (await runSlicer([
        'cook',
        made,
        ...[for (final k in cookedNames) '--$k'],
      ]) !=
      0) {
    return null;
  }
  if (await runSlicer(['cook', made, '--programs']) != 0) return null;
  return made;
}

/// Why remakes of [episode] are held: the `hold:` of its `metadata.yml` or
/// of an overlay it depends on (a person's note, such as S2's remakes
/// waiting for capture comparisons with Minecraft2.exe), or null.
String? holdOf(String episode) {
  for (final dir in [episode, ...SliceOverlays.of(episode).beneath]) {
    if (overlayMetadata(dir)?['hold'] case final String why) {
      return '${dir.substring(dir.lastIndexOf('/') + 1)}: $why';
    }
  }
  return null;
}

/// The step a making at [commit] adds to an episode's `provenance:`.
MadeStep madeStep(GameSlice s, String commit, String how) => (
  at: commit,
  step:
      '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: $how '
      '(mcsm slice ${s.args.join(' ')}; mcsm cook --programs)',
);

/// The newest modification time of the files under [dirs] (folders or
/// files; missing ones skipped), in milliseconds.
int newestUnder(Iterable<String> dirs) {
  var newest = 0;
  void take(FileSystemEntity e) {
    final t = e.statSync().modified.millisecondsSinceEpoch;
    if (t > newest) newest = t;
  }

  for (final d in dirs) {
    switch (FileSystemEntity.typeSync(d)) {
      case FileSystemEntityType.file:
        take(File(d));
      case FileSystemEntityType.directory:
        for (final e in Directory(d).listSync(recursive: true)) {
          if (e is File) take(e);
        }
      default:
    }
  }
  return newest;
}

/// The cooked records of [episode] that are missing or older than what
/// they are made from: its manifest and asset list, its records, flows and
/// scripts, the records and flows of its overlays on top, and
/// [beneathNewest] (the newest of its season's).
List<String> staleRecords(String episode, int beneathNewest) {
  final o = SliceOverlays.of(episode);
  final newest = [
    beneathNewest,
    newestUnder([
      '$episode/manifest.json',
      '$episode/$assetsFile',
      for (final d in const ['json', 'flows', 'scripts']) '$episode/$d',
      // A mod's records and dialogs; the cook reads shipped bytecode and
      // script views, not a mod's Lua.
      for (final m in o.mods)
        for (final d in const ['json', 'flows']) '$m/$d',
    ]),
  ].reduce((a, b) => a > b ? a : b);
  return [
    for (final k in cookedNames)
      if (File('$episode/cooked/$k.json') case final f
          when !f.existsSync() ||
              f.statSync().modified.millisecondsSinceEpoch < newest)
        k,
  ];
}

/// The newest of the files the cooked records of [season]'s episodes read
/// from the season's folder.
int seasonNewest(String game, String season) => newestUnder([
  for (final d in const ['json', 'flows', 'scripts']) '$game/$season/$d',
]);

/// Cooks [which] of [episode]'s records into its `cooked/`.
void cookRecords(String episode, Iterable<String> which) {
  for (final k in which) {
    final Object v = switch (k) {
      'agents' => cookAgents(episode),
      'symbols' => cookSymbols(episode),
      'schedule' => cookSchedule(episode),
      _ => branchTable(episode),
    };
    // The schedule is read whole at an episode's start: no indent.
    final encoder = k == 'schedule'
        ? const JsonEncoder()
        : const JsonEncoder.withIndent(' ');
    File('$episode/cooked/$k.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(encoder.convert(v));
  }
}

/// [s] made again and put in place of its episode in [game]: taken on its
/// own only where it adds to what the episode had, else with
/// [acceptChanges]. Returns whether it was taken.
Future<bool> remakeEpisode(
  GameSlice s, {
  required String game,
  required String installs,
  required String commit,
  required bool acceptChanges,
  required Slicer runSlicer,
  required StringSink out,
  required void Function(String) progress,
}) async {
  final episode = '$game/${s.name}';
  final staging = mcsmPath('work/game/${s.season}');
  final made = await makeSlice(
    s,
    installs: installs,
    staging: staging,
    runSlicer: runSlicer,
    progress: progress,
  );
  if (made == null) {
    out.writeln('${s.name}: the slice or its cook failed; as it was');
    return false;
  }
  // A remake replaces the episode on its own only where it adds: every file
  // the episode sees comes out the same, but the listings of what was made.
  if (Directory(episode).existsSync() && !acceptChanges) {
    final changed = await remakeChanges(episode, made);
    if (changed.isNotEmpty) {
      changed.take(10).forEach((p) => out.writeln('${s.name}: changes $p'));
      out.writeln(
        '${s.name}: ${changed.length} files change; left as it was '
        '(--accept-changes takes it)',
      );
      Directory(made).deleteSync(recursive: true);
      // Checked at this commit: not made again until the slicer changes.
      recordStep(episode, (
        at: commit,
        step:
            '${DateTime.now().toUtc().toIso8601String().substring(0, 10)}: '
            'a remake left it as it was (${changed.length} files would '
            'change, e.g. ${changed.first})',
      ));
      return false;
    }
  }
  progress('${s.name} putting in place');
  await mergeEpisode(
    episode,
    made,
    madeStep(s, commit, 'made whole by mcsm game'),
  );
  Directory(made).deleteSync(recursive: true);
  out.writeln('${s.name}: made at $commit');
  return true;
}

/// [season]'s folder of [game] made whole from [installs]: each of
/// [slices] sliced and cooked into staging, then the folder built from them
/// ([buildGameFolder]). Returns whether it was made.
Future<bool> buildSeason(
  String season,
  List<GameSlice> slices, {
  required String game,
  required String installs,
  required String commit,
  required Slicer runSlicer,
  required StringSink out,
  required void Function(String) progress,
}) async {
  final staging = mcsmPath('work/game/$season');
  final sources = <GameSource>[];
  for (final s in slices) {
    final made = await makeSlice(
      s,
      installs: installs,
      staging: staging,
      runSlicer: runSlicer,
      progress: progress,
    );
    if (made == null) {
      out.writeln('${s.name}: the slice or its cook failed; $season not made');
      return false;
    }
    sources.add((season: season, name: s.name, dir: made));
  }
  progress('$season putting in place');
  await buildGameFolder(
    game,
    sources,
    provenance: {
      for (final s in slices)
        s.name: [madeStep(s, commit, 'made whole by mcsm game')],
    },
    log: out.writeln,
  );
  Directory(staging).deleteSync(recursive: true);
  return true;
}

/// [step] added to [episode]'s `provenance:`, its other keys kept.
void recordStep(String episode, MadeStep step) {
  final meta = overlayMetadata(episode) ?? const {};
  File('$episode/${SliceOverlays.metadataFile}').writeAsStringSync(
    metadataText(
      '${episode.substring(episode.lastIndexOf('/') + 1)}: an episode of '
      '${SliceOverlays.dependenciesOf(meta).join(', ')}.',
      dependencies: SliceOverlays.dependenciesOf(meta),
      provenance: [...provenanceOf(meta), step],
      hold: meta['hold'] as String?,
    ),
  );
}
