// The setup's state as the player changes it, with the search for the installs
// and their checks, the folders that the player chooses and the game
// folder's choices.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show readMemory;

import 'setup_checks.dart';
import 'setup_conversion.dart';
import 'setup_data.dart';
import 'setup_estimate.dart';
import 'setup_import.dart';
import 'setup_look.dart' show madeMenuSeasons;
import 'setup_progress.dart';
import 'setup_texts.dart' show shortPath;
import 'setup_update.dart';
import 'tool_path.dart';

/// The bytes under [dir], read on a worker isolate. The worker's closure
/// holds [dir] alone, as an isolate cannot take the controller's process.
Future<int> _stagedBytes(String dir) => Isolate.run(() => folderBytes(dir));

/// Finds the installs of both seasons and checks each, on a worker isolate.
/// Each season takes its first usable install, else its first found.
Future<Map<int, SetupInstall>> searchInstalls({String? checkout}) =>
    Isolate.run(() async {
      final found = findInstalls(SetupHost.current(checkout: checkout));
      final out = <int, SetupInstall>{};
      for (final season in declaredSeasons()) {
        final of = [
          for (final c in found)
            if (c.folder.season.season == seasonIdOf(season)) c,
        ];
        InstallReport? first;
        InstallCandidate? firstAt;
        for (final c in of) {
          final r = await checkInstall(c.dir);
          if (r.usable) {
            out[season] = SetupInstall(report: r, store: c.store, found: of);
            break;
          }
          first ??= r;
          firstAt ??= c;
        }
        out[season] ??= SetupInstall(
          report: first,
          store: firstAt?.store,
          found: of,
        );
      }
      return out;
    });

/// The overlays that a session of [slice] reads by name, its own and those
/// beneath it.
Set<String> overlaysRead(String slice) => {
  baseNameOf(slice),
  for (final b in SliceOverlays.of(slice).beneath) baseNameOf(b),
};

/// The setup's state, which the setup's pages draw and change.
final class SetupController extends ChangeNotifier {
  SetupController({SetupState? state, String? folder})
    : _state =
          state ??
          SetupState(
            folder: folder ?? mcsmPath(''),
            cores: Platform.numberOfProcessors,
          ) {
    folderChanged.addListener(forgetGameFolder);
  }

  /// The player's setup, which the first start and Settings, Game share,
  /// and whose conversion goes on while the main menu shows.
  static final shared = SetupController();

  SetupState _state;
  SetupState get state => _state;

  set state(SetupState s) {
    _state = s;
    notifyListeners();
  }

  /// The tab shown, an index of the setup's tabs.
  int tab = 0;

  /// The seasons whose first episode the player was told is playable, or
  /// that was playable when the conversion's record was read.
  final announced = <int>{};

  /// Returns the seasons whose first episode is playable and that the
  /// player was not told of, of those that [shows] takes. Marks them told.
  List<int> takeReady([bool Function(int season)? shows]) {
    final fresh = [
      for (final s in _state.conversion.playable)
        if (!announced.contains(s) && (shows?.call(s) ?? true)) s,
    ];
    announced.addAll(fresh);
    return fresh;
  }

  void setTab(int t) {
    tab = t;
    notifyListeners();
  }

  /// Searches for the installs again and checks them.
  Future<void> search() async {
    if (_state.searching) return;
    state = _state.copyWith(searching: true);
    try {
      final found = await searchInstalls(checkout: mcsmRepo());
      // A folder that the player chose stays when the search finds none.
      state = _state.copyWith(
        installs: {
          for (final s in declaredSeasons())
            s: found[s]?.report == null && _state.installs[s]?.store == null
                ? _state.installs[s] ?? found[s]!
                : found[s]!,
        },
      );
    } finally {
      state = _state.copyWith(searching: false);
    }
  }

  /// Checks the folder [dir] that the player chose for [season] and takes
  /// it. A folder of the other season goes to that season.
  Future<void> chooseInstall(int season, String dir) async {
    final r = await checkInstall(dir);
    final s = switch (seasonOfId(r.season?.season ?? '')) {
      0 => season,
      final n => n,
    };
    final found = _state.installs[s]?.found ?? const [];
    state = _state.copyWith(
      installs: {
        ..._state.installs,
        s: SetupInstall(report: r, found: found),
      },
    );
  }

  /// Takes the install at [index] of the ones found for [season].
  Future<void> pickInstall(int season, int index) async {
    final found = _state.installs[season]?.found ?? const [];
    if (index < 0 || index >= found.length) return;
    final c = found[index];
    final r = await checkInstall(c.dir);
    state = _state.copyWith(
      installs: {
        ..._state.installs,
        season: SetupInstall(report: r, store: c.store, found: found),
      },
    );
  }

  /// Takes [dir] as the game folder and reads its disk's free space.
  Future<void> chooseFolder(String dir) async {
    state = _state.copyWith(folder: dir);
    await readFreeSpace();
  }

  /// Reads the free space of the game folder's disk and the free memory
  /// that Parallel Tasks' Auto is taken from.
  Future<void> readFreeSpace() async {
    final free = await freeDiskBytes(_state.folder);
    final memory = await freeMemoryGb();
    state = _state.copyWith(freeBytes: free, freeMemoryGb: memory);
  }

  void setSeasons(SetupSeasons s) => state = _state.copyWith(seasons: s);

  /// The menu's sounds of the setup's look are made.
  void soundsMade() => state = _state.copyWith(
    conversion: _conversion(sounds: ConvertState.done),
  );

  /// The seasons whose menu's files are made in the data folder, as read
  /// at the first ask and after [menuFilesMade].
  late Set<int> menuFiles = madeMenuSeasons();

  /// Reads the seasons whose menu's files are made again.
  void menuFilesMade() {
    menuFiles = madeMenuSeasons();
    notifyListeners();
  }

  /// The seasons of a conversion that has begun and not finished whose
  /// menu's files are made. The main menu shows them before their first
  /// episode is converted.
  // alloc-cold: the menus' pages and the player's choice of a screen.
  Set<int> get earlySeasons {
    final c = _state.conversion;
    if (!c.started || c.finished) return const {};
    return {
      for (final e in c.episodes)
        if (menuFiles.contains(e.season)) e.season,
    };
  }

  ToolProgress? _progress;
  ConversionRun? _run;
  final _clock = Stopwatch();
  Duration _spentBefore = Duration.zero;
  int _playable = 0;

  /// The minutes that the overlays made from their slicing took on this
  /// computer, and their minutes of [overlayMinutes]. Their ratio is the
  /// pace of the estimate.
  double _paceMinutes = 0, _paceBase = 0;

  double? get _pace => paceOf(_paceMinutes, _paceBase);

  /// The record of the conversion in the data folder.
  late final journal = SetupJournal(File(mcsmPath('setup.json')));

  /// Starts the conversion of the chosen seasons, or continues one that
  /// paused or stopped, with the `mcsm` tool at [tool]. Returns once the
  /// tool has ended.
  // alloc-cold: a conversion's start.
  Future<void> convert({String? tool}) async {
    if (_run?.running ?? false) return;
    final s = _state;
    final game = gameFolderIn(s.folder);
    // A check of the setup converts the episodes of `MCSM_SETUP_ONLY`,
    // such as `ep101,ep102`, without the overlays of their options.
    final only = Platform.environment['MCSM_SETUP_ONLY'];
    // The rows and the weights of the progress are of episodes only.
    for (final o in only?.split(',') ?? const <String>[]) {
      if (!plannedEpisodes(declaredSeasons()).contains(o)) {
        throw StateError(
          'MCSM_SETUP_ONLY takes episodes such as '
          '${plannedEpisodes(declaredSeasons()).take(2).join(',')}, not $o',
        );
      }
    }
    final options = [
      if (only == null)
        for (final o in setupOptions())
          if (s.chosenOptions.contains(o.option)) o.option,
    ];
    // A run of some episodes does not balance their seasons.
    final p = _progress ??= ToolProgress(
      only == null ? plannedEpisodes(s.chosen) : only.split(','),
      options: options,
      balances: only == null ? s.chosen : const [],
    );
    for (final MapEntry(:key, :value) in s.conversion.balances.entries) {
      if (value.isDone && p.balances.containsKey(key)) {
        p.balances[key] = SetupPart.made;
      }
    }
    // A resumed conversion keeps the overlays that are made. One made over
    // other files of its season, as one copied from another computer, is
    // rebuilt by the run and counts as one to make.
    bool foreign(String o) =>
        !madeOverBeneath(game, o, SliceOverlays.metadataOf('$game/$o'));
    for (final e in s.conversion.episodes) {
      if (!e.playable || !p.episodes.containsKey(e.overlay)) continue;
      if (foreign(setupOverlay(e.overlay, null))) continue;
      p.episodes[e.overlay] = SetupEpisode(
        e.overlay,
        base: SetupPart.made,
        options: {
          for (final o in options)
            o:
                (e.options[o]?.isDone ?? false) &&
                    !foreign(setupOverlay(e.overlay, o))
                ? SetupPart.made
                : const SetupPart(),
        },
      );
    }
    p
      ..begin()
      ..sounds = s.conversion.sounds;
    // The tools and the next start find the installs and the game folder
    // in the settings.
    final before = gameDir();
    writeSettings({
      'installs': {
        for (final season in s.chosen)
          seasonIdOf(season): s.installs[season]!.report!.dir,
      },
      'game': game == mcsmPath('converted/game') ? null : game,
    });
    // The menu reads the new place at once: a place with nothing to play
    // keeps the player in the setup.
    if (gameDir() != before) folderChanged.value++;
    final exe = tool ?? mcsmToolPath();
    // The tool stages each overlay in the data folder that it is given.
    final staging = mcsmPath('work/game');
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final run = _run = ConversionRun(
      progress: p,
      tool: exe ?? 'mcsm',
      args: [
        ...conversionArgs(
          only == null
              ? s
              : s.copyWith(
                  options: const {},
                  seasons: SetupSeasons.only(
                    episodePlace(only.split(',').first).season,
                  ),
                ),
          game,
        ),
        if (only != null) '--slice=$only',
      ],
      game: game,
      log: File(mcsmPath('logs/setup-$date.log')),
      onChange: _fromRun,
      need: () => spaceNeed(
        p.episodes.values.toList(),
        jobs: _state.jobs,
        balances: p.balances,
      ),
      staged: () => _stagedBytes(staging),
      readyToBalance: _readyToBalance,
      environment: {'MCSM_DATA': mcsmPath(''), 'MCSM_SHADER_JOBS': '${s.jobs}'},
    );
    _clock.start();
    _fromRun();
    // The time spent and the time left move during a step that prints no
    // line for an hour, such as the slicing of an S2 episode.
    final tick = Timer.periodic(const Duration(seconds: 20), (_) => _fromRun());
    await run.run();
    tick.cancel();
    _clock.stop();
    _holding = null;
    _balanced();
    _fromRun();
    folderChanged.value++;
    if (p.finished) await runChecks();
  }

  /// The overlays of the game folder by name, such as `ep101` and `s1`,
  /// that the player reads now, which the player's host sets. A season's
  /// balance waits while an episode of the season plays.
  Set<String> Function() inUse = () => const {};

  /// The season whose balance runs, 1 or 2, null while none runs. Its
  /// episodes do not start meanwhile ([busyOverlays]).
  final balancing = ValueNotifier<int?>(null);

  /// The season whose balance waits for its episode in play to end.
  int? _holding;

  /// Allows the balance of [season] (`s1`) once no episode of it plays.
  /// The season's episodes are then busy until the balance ends.
  // alloc-cold: once per season of a conversion.
  Future<bool> _readyToBalance(String season) async {
    final n = int.parse(season.substring(1));
    while (inUse().contains(season)) {
      if (!(_run?.running ?? false)) return false;
      if (_holding != n) {
        _holding = n;
        _fromRun();
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (!(_run?.running ?? false)) return false;
    _holding = null;
    busyOverlays.add(season);
    balancing.value = n;
    folderChanged.value++;
    _fromRun();
    return true;
  }

  /// Ends the busy state of a season whose balance is done or whose tool
  /// ended.
  void _balanced() {
    final n = balancing.value;
    if (n == null) return;
    final b = _progress?.balances[n];
    // Allowed and not started yet, or in work.
    if ((_run?.running ?? false) &&
        b != null &&
        !b.isDone &&
        b.state != ConvertState.stopped) {
      return;
    }
    busyOverlays.remove(seasonIdOf(n));
    balancing.value = null;
    folderChanged.value++;
  }

  /// Counts the changes of the game folder's playable episodes: an update
  /// or a conversion that ended, an episode that became playable.
  final folderChanged = ValueNotifier<int>(0);

  /// Drops this isolate's reads of the game folder's overlays. The tool
  /// writes an overlay's archives anew, such as an episode's cooked records
  /// at a conversion's end, and an index of the old archive gives wrong
  /// places in the new file that a mapped read opens by its path.
  // alloc-cold: once per change of the game folder.
  static void forgetGameFolder() {
    final game = Directory(gameDir());
    if (!game.existsSync()) return;
    for (final d in game.listSync().whereType<Directory>()) {
      SliceOverlays.forget(d.path);
    }
  }

  /// The update of the game folder in work or last run, null before one.
  UpdateProgress? update;

  /// The update of the game folder runs.
  bool get updating =>
      _run?.running == true && identical(_run?.progress, update);

  /// Runs `mcsm game update` over the game folder, which migrates the
  /// overlays that this player does not read yet, with the `mcsm` tool at
  /// [tool]. Returns once the tool has ended.
  // alloc-cold: an update's start.
  Future<void> updateGameFolder({String? tool}) async {
    if (_run?.running ?? false) return;
    final game = gameDir();
    final u = update = UpdateProgress(overlaysToUpdate(game));
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final run = _run = ConversionRun(
      progress: u,
      tool: tool ?? mcsmToolPath() ?? 'mcsm',
      args: [
        'game',
        'update',
        '--out=$game',
        '--stop-with-stdin',
        '--migrations-only',
        if (_state.tasks != 0) '--jobs=${_state.tasks}',
      ],
      game: game,
      log: File(mcsmPath('logs/setup-$date.log')),
      onChange: notifyListeners,
      environment: {'MCSM_DATA': mcsmPath('')},
    );
    notifyListeners();
    await run.run();
    notifyListeners();
    folderChanged.value++;
  }

  /// Makes the overlays of the optional option [option] beside each
  /// episode by a conversion of the chosen seasons ([convert]) with the
  /// tool at [tool]. Returns false without a run when no season is chosen
  /// or a chosen season has no checked install: the setup's page of the
  /// choices then starts the conversion.
  bool addOption(String option, {String? tool}) {
    if (toolRunning) return false;
    setOption(option, true);
    final s = _state;
    if (s.chosen.isEmpty ||
        !s.chosen.every((c) => s.installs[c]?.report != null)) {
      return false;
    }
    unawaited(convert(tool: tool));
    return true;
  }

  /// Deletes the layers of the optional option [option] from each episode
  /// with `mcsm game update --remove-options` ([removeOptionArgs]) and the
  /// `mcsm` tool at [tool]. The episodes' bases and default layers stay as
  /// they are. Returns once the tool has ended.
  // alloc-cold: a removal's start.
  Future<void> removeOption(String option, {String? tool}) async {
    if (toolRunning) return;
    setOption(option, false);
    final game = gameDir();
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final run = _run = ConversionRun(
      progress: update = UpdateProgress(const []),
      tool: tool ?? mcsmToolPath() ?? 'mcsm',
      args: removeOptionArgs(_state, game, option),
      game: game,
      log: File(mcsmPath('logs/setup-$date.log')),
      onChange: notifyListeners,
      environment: {'MCSM_DATA': mcsmPath('')},
    );
    notifyListeners();
    await run.run();
    forgetGameFolder();
    notifyListeners();
    folderChanged.value++;
  }

  /// The import of episodes in work or last run, null before one.
  ImportProgress? imports;

  /// The import of episodes runs.
  bool get importing =>
      _run?.running == true && identical(_run?.progress, imports);

  /// Another run of the tool works on the game folder.
  bool get toolRunning => _run?.running ?? false;

  /// Takes in the overlays of [folders] with `mcsm game import` and the
  /// `mcsm` tool at [tool] once the disk of the game folder has the space
  /// that they need ([importNeed]). An overlay of the same name that the
  /// game folder has stays as it is. Each overlay of the import is busy
  /// until it is taken in, and the menu then lists it. Returns once the
  /// tool has ended. [game] and [log] take the game folder and the
  /// setup's log of the data folder by default.
  // alloc-cold: an import's start.
  Future<void> importEpisodes(
    List<String> folders, {
    String? tool,
    String? game,
    File? log,
    Future<int?> Function(String path) freeBytes = freeDiskBytes,
  }) async {
    if ((_run?.running ?? false) || folders.isEmpty) return;
    final into = game ?? gameDir();
    final from = folders.length == 1
        ? shortPath(folders.first)
        : '${folders.length} folders';
    final plan = await planImportApart(into, folders);
    final p = imports = ImportProgress(plan, from: from);
    final free = await freeBytes(into);
    final need = importNeed(plan);
    if (free != null && free < need) {
      p.stopped = importSpaceText(shortPath(into), free, need);
      notifyListeners();
      return;
    }
    final all = {
      for (final o in [...plan.overlays, ...plan.seasons]) o.name,
    };
    final busy = {...all};
    busyOverlays.addAll(busy);
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final run = _run = ConversionRun(
      progress: p,
      tool: tool ?? mcsmToolPath() ?? 'mcsm',
      args: ['game', 'import', '--out=$into', '--stop-with-stdin', ...folders],
      game: into,
      log: log ?? File(mcsmPath('logs/setup-$date.log')),
      onChange: () {
        // An overlay taken in plays at once.
        final done = [
          for (final o in p.taken)
            if (busy.remove(o)) o,
        ];
        busyOverlays.removeAll(done);
        notifyListeners();
        if (done.isNotEmpty) folderChanged.value++;
      },
      freeBytes: freeBytes,
      stopText: (kind, reason, error) => importStopText(
        kind,
        at: p.current,
        disk: shortPath(into),
        reason: reason,
        error: error,
      ),
      environment: {'MCSM_DATA': mcsmPath('')},
    );
    notifyListeners();
    await run.run();
    busyOverlays.removeAll(busy);
    for (final o in all) {
      SliceOverlays.forget('$into/$o');
    }
    if (p.finished) {
      p.unplayable = [
        for (final o in p.taken)
          if (overlayProblem('$into/$o') != null) o,
      ];
    }
    notifyListeners();
    folderChanged.value++;
  }

  /// Runs the fast checks of the game folder, each result shown as it
  /// comes, and reads each season's size.
  // alloc-cold: a check of the made folder.
  Future<void> runChecks() async {
    final game = gameDir();
    final seasons = [
      for (final s in declaredSeasons())
        if (episodeOverlays(game, s).isNotEmpty) s,
    ];
    final full = _state.checks[ReadyCheck.full];
    state = _state.copyWith(
      checks: {ReadyCheck.full: ?full},
      seasonBytes: await measureSeasons(game, seasons),
    );
    await runFastChecks(
      game,
      seasons,
      onResult: (c, r) =>
          state = _state.copyWith(checks: {..._state.checks, c: r}),
    );
  }

  /// Reads every file of the game folder with the `mcsm` tool at [tool]
  /// (`mcsm game check --files`).
  // alloc-cold: a check of the made folder.
  Future<void> fullCheck({String? tool}) async {
    if (_state.fullChecking) return;
    state = _state.copyWith(fullChecking: true);
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final log = File(mcsmPath('logs/setup-$date.log'))
      ..parent.createSync(recursive: true);
    var ok = false;
    try {
      final r = await Process.run(
        tool ?? mcsmToolPath() ?? 'mcsm',
        ['game', 'check', '--files', '--out=${gameDir()}'],
        environment: {'MCSM_DATA': mcsmPath('')},
        // The tool writes UTF-8. The default on Windows is the code page.
        stdoutEncoding: const Utf8Codec(allowMalformed: true),
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      );
      log.writeAsStringSync('${r.stdout}${r.stderr}', mode: FileMode.append);
      ok = r.exitCode == 0;
    } on ProcessException catch (e) {
      log.writeAsStringSync('${e.message}\n', mode: FileMode.append);
    }
    state = _state.copyWith(
      fullChecking: false,
      checks: {
        ..._state.checks,
        ReadyCheck.full: ok ? CheckState.passed : CheckState.failed,
      },
    );
  }

  /// Ends the conversion after the step in work.
  void pause() => _run?.pause();

  /// Ends the conversion now.
  void stopConversion() => _run?.stop();

  /// The log of the conversion, opened in the system's viewer.
  Future<void> showLog() async {
    final log = _run?.log;
    if (log == null || !log.existsSync()) return;
    final (cmd, args) = Platform.isMacOS
        ? ('open', ['-t', log.path])
        : Platform.isWindows
        ? ('cmd', ['/c', 'start', '', log.path])
        : ('xdg-open', [log.path]);
    await Process.start(cmd, args, mode: ProcessStartMode.detached);
  }

  SetupConversion _conversion({ConvertState? sounds}) {
    final c = _state.conversion;
    final p = _progress;
    final run = _run;
    final spent = _spentBefore + _clock.elapsed;
    final at = DateTime.now();
    final next = SetupConversion(
      episodes: p == null ? c.episodes : p.episodes.values.toList(),
      sounds: sounds ?? p?.sounds ?? c.sounds,
      soundsDone: p?.soundsDone ?? c.soundsDone,
      soundsSeason: c.soundsSeason,
      spent: spent,
      running: run?.running ?? false,
      paused: run?.paused ?? false,
      at: at,
      balances: p == null ? c.balances : Map.of(p.balances),
    );
    // The pace is measured each time an overlay is made, as the time spent
    // in a long step without a line would make it drift.
    if (p != null) {
      for (final t in p.madeTimes) {
        _paceMinutes += t.minutes;
        _paceBase += t.base;
      }
      p.madeTimes.clear();
    }
    return SetupConversion(
      episodes: next.episodes,
      sounds: next.sounds,
      soundsDone: next.soundsDone,
      soundsSeason: next.soundsSeason,
      spent: spent,
      running: next.running,
      paused: next.paused,
      at: at,
      left: next.started
          ? estimateLeft(
              next,
              paceAt(_paceMinutes, _paceBase, next.episodes, at),
              at,
              jobs: _state.jobs,
            )
          : null,
      measured: _pace != null,
      balances: next.balances,
      holding: _holding,
      balanceStop:
          next.balances.values.any((b) => b.state == ConvertState.stopped)
          ? run?.stopped
          : null,
    );
  }

  void _fromRun() {
    _balanced();
    final before = {
      for (final e in _state.conversion.episodes) e.overlay: e.state,
    };
    state = _state.copyWith(conversion: _conversion());
    final changed = _state.conversion.episodes.any(
      (e) => before[e.overlay] != e.state,
    );
    final playable = _state.conversion.episodes.where((e) => e.playable).length;
    if (playable != _playable) {
      _playable = playable;
      folderChanged.value++;
    }
    if (changed || !(_run?.running ?? false)) {
      journal.write(
        _state,
        finished: _progress?.finished ?? false,
        pace: (minutes: _paceMinutes, base: _paceBase),
      );
    }
  }

  /// Takes the choices and the episodes' states of the conversion that
  /// `setup.json` records, checking its installs again. Returns false when
  /// none is recorded or it finished.
  // alloc-cold: a start of the player.
  Future<bool> restore() async {
    // A running conversion's state is newer than its record.
    if (_run?.running ?? false) return false;
    final j = journal.read();
    if (j == null || j['finished'] == true) return false;
    _spentBefore = Duration(seconds: (j['spent'] as num?)?.toInt() ?? 0);
    // The recorded time holds the clock's time of this player.
    _clock.reset();
    _paceMinutes = (j['paceMinutes'] as num?)?.toDouble() ?? 0;
    _paceBase = (j['paceBase'] as num?)?.toDouble() ?? 0;
    final states = (j['episodes'] as Map?)?.cast<String, Object?>() ?? {};
    // A record of 0.3 keeps `female`, a later one the options.
    final options = switch (j) {
      {'options': final List l} => {for (final o in l) '$o'},
      {'female': false} => <String>{},
      {'female': true} => defaultSetupOptions(),
      _ => _state.chosenOptions,
    };
    final game = gameFolderIn(j['folder'] as String? ?? _state.folder);
    // A season is balanced once its episodes are done and the game folder
    // has no balance of it waiting.
    final balances = {
      for (final season in declaredSeasons())
        if (states.keys.any((e) => episodePlace(e).season == season))
          season:
              states.entries
                      .where((e) => episodePlace(e.key).season == season)
                      .every((e) => e.value == 'done') &&
                  !seasonUnbalanced(
                    SliceOverlays.metadataOf('$game/${seasonIdOf(season)}'),
                  )
              ? SetupPart.made
              : const SetupPart(),
    };
    final restored = _state.copyWith(
      folder: j['folder'] as String? ?? _state.folder,
      seasons: SetupSeasons.byName(j['seasons']),
      options: options,
      tasks: (j['tasks'] as num?)?.toInt(),
      conversion: SetupConversion(
        sounds: ConvertState.done,
        balances: balances,
        episodes: [
          for (final MapEntry(:key, :value) in states.entries)
            SetupEpisode(
              key,
              base: value == 'done' || value == 'playable'
                  ? SetupPart.made
                  : const SetupPart(),
              options: {
                for (final o in setupOptions())
                  if (options.contains(o.option))
                    o.option: value == 'done'
                        ? SetupPart.made
                        : const SetupPart(),
              },
            ),
        ],
      ),
    );
    // A first episode made before this start is not news.
    announced.addAll(restored.conversion.playable);
    state = restored;
    final installs = (j['installs'] as Map?)?.cast<String, Object?>() ?? {};
    for (final MapEntry(:key, :value) in installs.entries) {
      if (value is String && seasonOfId(key) != 0) {
        await chooseInstall(seasonOfId(key), value);
      }
    }
    tab = 2;
    notifyListeners();
    return true;
  }

  /// Makes the overlays of the option [option] in the conversion, or not.
  void setOption(String option, bool on) => state = _state.copyWith(
    options: on
        ? {..._state.chosenOptions, option}
        : ({..._state.chosenOptions}..remove(option)),
  );
  void setTasks(int n) => state = _state.copyWith(tasks: n);
}

/// The memory free for new work in whole GB as the tool's Auto counts it
/// in `defaultJobs` of `game_jobs.dart`. That is the OS's available memory,
/// or half of the physical memory on macOS, which gives none, and at most
/// the room that a cgroup or the commit limit leaves. Returns 0 when the OS
/// does not say.
Future<int> freeMemoryGb() async {
  try {
    final r = readMemory();
    final room = [
      r.availableMb ?? r.physicalMb ~/ 2,
      ?r.cgroupRoomMb,
      ?r.commitRoomMb,
    ].reduce(min);
    return room ~/ 1024;
  } on Object catch (_) {
    return 0;
  }
}
