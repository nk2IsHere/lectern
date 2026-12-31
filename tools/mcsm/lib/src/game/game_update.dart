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
import '../cook/cook_into.dart';
import '../cook/cook_schedule.dart';
import '../cook/cook_symbols.dart';
import 'game_folder.dart';
import 'game_metadata.dart';
import 'game_pack.dart';
import 'game_remake.dart';

/// One slice of the game folder and how the slicer makes it: the season,
/// the slice's name, and the arguments of `mcsm slice` after the install.
typedef GameSlice = ({String season, String name, List<String> args});

/// Runs `mcsm <args>` (the slice and cook commands) and returns its code.
typedef Slicer = Future<int> Function(List<String> args);

/// The cooked records an episode's own files make, by name in `cooked/`.
const cookedNames = ['agents', 'symbols', 'branches', 'schedule'];

/// [s] sliced whole from its season's install in [installs] into [staging], its records cooked,
/// then its scenes and programs, packed with [intoArchive] or a folder;
/// the slice's folder, or null when a step failed. A slice staged before
/// whose [madeOk] holds its [stagedRecord] is taken as it is. The records
/// go first. A scene's cook lists `cooked/agents.json`
/// among its inputs, so a scene cooked before the records is stale at the
/// next cook and its stamp differs from an episode cooked again. The
/// schedule goes last, as it reads the scenes' cooked inputs.
Future<String?> makeSlice(
  GameSlice s, {
  required Map<String, String> installs,
  required String staging,
  required Slicer runSlicer,
  required void Function(String) progress,
  bool intoArchive = true,
  String? commit,
  List<String> reuse = const [],
}) async {
  final made = '$staging/slices/${s.name}';
  final ok = File('$made.$madeOk');
  final record = stagedRecord(
    s,
    installs: installs,
    intoArchive: intoArchive,
    commit: commit,
  );
  if (stagedOk(staging, s.name) == record) {
    progress('${s.name} taking the staged slice');
    return made;
  }
  dropStaged(staging, s.name);
  progress('${s.name} slicing');
  if (await runSlicer([
        'slice',
        installs[s.season]!,
        ...s.args,
        '--out=$staging',
        '--into=${intoArchive ? 'archive' : 'folder'}',
        // The slice lists its textures for the later slices of [commit] and
        // takes those of [reuse] that are the same.
        if (commit != null) '--commit=$commit',
        if (reuse.isNotEmpty) '--reuse=${reuse.join(',')}',
      ]) !=
      0) {
    return null;
  }
  progress('${s.name} cooking');
  if (await runSlicer([
        'cook',
        made,
        ...[
          for (final k in cookedNames)
            if (k != 'schedule') '--$k',
        ],
      ]) !=
      0) {
    return null;
  }
  progress('${s.name} cooking programs');
  if (await runSlicer(['cook', made, '--programs', '--progress']) != 0) {
    return null;
  }
  progress('${s.name} cooking schedule');
  if (await runSlicer(['cook', made, '--schedule']) != 0) return null;
  // The mark comes after the slice's files are on the disk. A power loss
  // must not leave a mark over files that were never written.
  if (intoArchive) syncFiles(made);
  ok
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(record, flush: true);
  return made;
}

/// The ending of the file beside a staged slice that marks its cook as
/// finished ([makeSlice]), such as `ep101.made.ok`. It holds the slice's
/// [stagedRecord].
const madeOk = 'made.ok';

/// The text of [madeOk] for [s] sliced from [installs] in its form
/// [intoArchive] by the tool at [commit]. A staged slice is taken only with
/// the same text.
String stagedRecord(
  GameSlice s, {
  required Map<String, String> installs,
  required bool intoArchive,
  String? commit,
}) => [
  installs[s.season]!,
  ...s.args,
  intoArchive ? 'archive' : 'folder',
  'commit ${commit ?? ''}',
].join('\n');

/// The text of the [madeOk] of the slice [name] in [staging] when its
/// folder is there, else null.
String? stagedOk(String staging, String name) {
  final ok = File('$staging/slices/$name.$madeOk');
  if (!ok.existsSync() || !Directory('$staging/slices/$name').existsSync()) {
    return null;
  }
  try {
    return ok.readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

/// Deletes the staged slice [name] of [staging], its [madeOk] first. A stop
/// within the deletion leaves a folder without its mark, which no make
/// takes.
void dropStaged(String staging, String name) {
  final ok = File('$staging/slices/$name.$madeOk');
  if (ok.existsSync()) ok.deleteSync();
  final dir = Directory('$staging/slices/$name');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
}

/// Writes each file under [dir] through to the disk.
void syncFiles(String dir) {
  if (!Directory(dir).existsSync()) return;
  for (final f in Directory(dir).listSync(recursive: true)) {
    if (f is! File) continue;
    final r = f.openSync(mode: FileMode.append);
    try {
      r.flushSync();
    } finally {
      r.closeSync();
    }
  }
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

/// The newest modification time of the files [rels] of the overlay [dir]
/// itself (files or folders; missing ones skipped), in milliseconds. An
/// archive's entries have their times in steps of two seconds.
int newestUnder(String dir, Iterable<String> rels) {
  var newest = 0;
  void take(GameFile f) {
    final t = f.modified.millisecondsSinceEpoch;
    if (t > newest) newest = t;
  }

  for (final rel in rels) {
    if (overlayGameFile(dir, rel) case final f?) {
      take(f);
      continue;
    }
    for (final e in overlayEntries(dir, rel, recursive: true)) {
      if (e.file case final f?) take(f);
    }
  }
  return newest;
}

/// The cooked records of [episode] that are missing or older than what
/// they are made from: its manifest and asset list, its records, flows and
/// scripts, the records and flows of its overlays on top, and
/// [beneathNewest] (the newest of its season's). The schedule is also
/// stale when older than its scenes' cooks (`cooked/<scene>/cooked.json`).
List<String> staleRecords(String episode, int beneathNewest) {
  final o = SliceOverlays.of(episode);
  // A layer's own files are also in the base that it was split from.
  final own = [episode, ...o.beneath.where(SliceOverlays.isBase)];
  int newestOwn(List<String> rels) =>
      own.map((d) => newestUnder(d, rels)).reduce((a, b) => a > b ? a : b);
  final newest = [
    beneathNewest,
    newestOwn([
      'manifest.json',
      assetsFile,
      ...const ['json', 'flows', 'scripts'],
    ]),
    // A mod's records and dialogs; the cook reads shipped bytecode and
    // script views, not a mod's Lua.
    for (final m in o.mods) newestUnder(m, const ['json', 'flows']),
  ].reduce((a, b) => a > b ? a : b);
  final scenes = newestOwn([
    for (final d in own)
      for (final e in overlayEntries(d, 'cooked'))
        if (e.file == null) '${e.rel}/cooked.json',
  ]);
  return [
    for (final k in cookedNames)
      if (own
              .map((d) => overlayGameFile(d, 'cooked/$k.json'))
              .nonNulls
              .firstOrNull
          case final f
          when f == null ||
              f.modified.millisecondsSinceEpoch <
                  (k == 'schedule' && scenes > newest ? scenes : newest))
        k,
  ];
}

/// True for the overlay [episode] when its making stopped between its
/// `metadata.yml` and its put in place, as a failed [mergeEpisode] leaves
/// it. The next update makes it again.
bool unmadeEpisode(String episode) {
  final meta = overlayMetadata(episode);
  return meta != null && lastMade(meta) == null && ownFiles(episode).isEmpty;
}

/// The line that says why the records of [episode], whose overlay is
/// [name], are not cooked, or null when its manifest is found.
String? uncooked(String episode, String name) {
  if (overlayGameFile(episode, 'manifest.json') != null) return null;
  return unmadeEpisode(episode)
      ? '$name: not made, the next update makes it'
      : '$name: no manifest.json, its records are not cooked; make it again '
            'with `mcsm game remake $name`';
}

/// The newest of the files the cooked records of [season]'s episodes read
/// from the season's folder.
int seasonNewest(String game, String season) =>
    newestUnder('$game/$season', const ['json', 'flows', 'scripts']);

/// Cooks [which] of [episode]'s records into its `cooked/`, of a packed
/// episode into its cooked archive.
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
    // Written whole beside its path and renamed over it, as a stop in the
    // write would leave a part of it over the archive's entry.
    final made = File('$episode/cooked/$k.json.$pid.new')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(encoder.convert(v));
    replaceFile(made.path, '$episode/cooked/$k.json');
  }
  if (PackedLayer.packedAt(episode)) foldCook(episode, const {});
}

/// [s] made again and put in place of its episode in [game]: taken on its
/// own only where it adds to what the episode had, else with
/// [acceptChanges]. It is made packed with [intoArchive], by default in the
/// episode's form, packed for a new one. Returns whether it was taken.
Future<bool> remakeEpisode(
  GameSlice s, {
  required String game,
  required Map<String, String> installs,
  required String commit,
  required bool acceptChanges,
  required Slicer runSlicer,
  required StringSink out,
  required void Function(String) progress,
  bool? intoArchive,
  List<String> reuse = const [],
  String? staging,
}) async {
  final episode = '$game/${s.name}';
  final packed = remakeForm(episode, intoArchive);
  staging ??= seasonStaging(s.season);
  final made = await makeSlice(
    s,
    installs: installs,
    staging: staging,
    runSlicer: runSlicer,
    progress: progress,
    intoArchive: packed,
    commit: commit,
    reuse: reuse,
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
  startOverlay(episode, s.season);
  await mergeEpisode(
    episode,
    made,
    madeStep(s, commit, 'made whole by mcsm game'),
    intoArchive: packed,
  );
  restampRecords(episode, seasonNewest(game, s.season));
  dropStaged(staging, s.name);
  out.writeln('${s.name}: made at $commit');
  return true;
}

/// Writes the cooked records of [episode] that are older than
/// [beneathNewest] again with their own bytes. A slice staged before its
/// season was made has records cooked from its own files, which hold the
/// episode's whole view. The season's later times must not make them read
/// as stale, as a cook of the view in the folder can give other records.
void restampRecords(String episode, int beneathNewest) {
  final old = [
    for (final k in cookedNames)
      if (overlayGameFile(episode, 'cooked/$k.json') case final f?
          when f.modified.millisecondsSinceEpoch < beneathNewest)
        (k, f.bytes()),
  ];
  if (old.isEmpty) return;
  for (final (k, bytes) in old) {
    final made = File('$episode/cooked/$k.json.$pid.new')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    made.renameSync('$episode/cooked/$k.json');
  }
  if (PackedLayer.packedAt(episode)) foldCook(episode, const {});
  SliceOverlays.forget(episode);
}

/// Returns whether a remake of [episode] is packed. That is [intoArchive]
/// when given, else the episode's own form. A new episode, or one whose
/// making stopped before it held files, is packed.
bool remakeForm(String episode, bool? intoArchive) =>
    intoArchive ??
    (!Directory(episode).existsSync() ||
        ownFiles(episode).isEmpty ||
        PackedLayer.packedAt(episode));

/// The staging folder of [season]'s slices, `work/game/<season>` of the
/// data folder or of [root].
String seasonStaging(String season, {String? root}) =>
    root == null ? mcsmPath('work/game/$season') : '$root/$season';

/// [season]'s folder of [game] made whole from its install in [installs]: each of
/// [slices] sliced and cooked into staging as a folder, then the folder
/// built from them ([buildGameFolder]) and with [intoArchive] each of its
/// overlays packed in the order of first need. [staging] is by default
/// `work/game/<season>` of the data folder. Returns whether it was made.
Future<bool> buildSeason(
  String season,
  List<GameSlice> slices, {
  required String game,
  required Map<String, String> installs,
  required String commit,
  required Slicer runSlicer,
  required StringSink out,
  required void Function(String) progress,
  bool intoArchive = true,
  String? staging,
}) async {
  if (slices.isEmpty) {
    out.writeln(
      '$season: no chosen slice belongs to it, nothing was converted',
    );
    return false;
  }
  staging ??= seasonStaging(season);
  final sources = <GameSource>[];
  for (final s in slices) {
    final made = await makeSlice(
      s,
      installs: installs,
      staging: staging,
      runSlicer: runSlicer,
      progress: progress,
      intoArchive: false,
      commit: commit,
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
  if (intoArchive) {
    for (final name in [season, for (final s in slices) s.name]) {
      progress('$name packing');
      packOverlay('$game/$name', order: needOrder(game, name));
    }
  }
  // The slices' texture lists stay for the season's later slices of this
  // commit (slice_reuse.dart). The slices that later episodes staged beside
  // this one stay for their own runs.
  for (final s in slices) {
    dropStaged(staging, s.name);
  }
  for (final s in slices) {
    out.writeln('${s.name}: made at $commit');
  }
  return true;
}

/// A `metadata.yml` with [season] beneath written for the new overlay
/// [episode], such as an episode's female one (`ep101_female`); an existing
/// overlay is left as it is.
void startOverlay(String episode, String season) {
  if (overlayMetadata(episode) != null) return;
  File('$episode/${SliceOverlays.metadataFile}')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      metadataText(
        '${episode.substring(episode.lastIndexOf('/') + 1)}: an episode of '
        '$season.',
        dependencies: [season],
      ),
    );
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
      format: overlayFormat(meta),
      compatible: compatibleOf(meta),
      migrating: migratingTo(meta),
      unbalanced: seasonUnbalanced(meta),
      contents: contentsOf(meta),
      base: baseOf(meta),
      metal: metalOf(meta),
    ),
  );
}

/// The commit that the steps of `game update` record, the [release]'s own
/// without a checkout, else the checkout [repo]'s.
Future<String> updateCommit(String? repo, McsmRelease? release) async =>
    repo == null
    ? release!.commit
    : (await Process.run('git', [
        '-C',
        repo,
        'rev-parse',
        '--short=8',
        'HEAD',
      ])).stdout.toString().trim();
