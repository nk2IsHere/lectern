// The conversion that the setup runs: the `mcsm` tool's `game update` as a
// child process with the setup's choices, its lines into the Conversion
// tab and its log, Pause, Stop, the space check before each episode and the
// words of each way it stops. `setup.json` in the data folder keeps the
// choices and each episode's state for a resume.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mcsm_paths/mcsm_paths.dart' show replaceFile;
import 'package:mcsm_setup/mcsm_setup.dart' show ProcessJob, freeDiskBytes;

import 'setup_data.dart';
import 'setup_progress.dart';

/// The arguments of `mcsm` that convert [s]'s chosen seasons into [game].
List<String> conversionArgs(SetupState s, String game) {
  final chosen = s.chosen;
  return [
    'game',
    'update',
    '--out=$game',
    '--stop-with-stdin',
    '--ask-to-balance',
    for (final season in chosen)
      '--${seasonIdOf(season)}=${s.installs[season]!.report!.dir}',
    if (chosen.length == 1) '--season=${seasonIdOf(chosen.first)}',
    '--options=${[for (final o in setupOptions())
      if (s.chosenOptions.contains(o.option)) o.option].join(',')}',
    // Auto leaves the count to the tool, which reads the cores and the free
    // memory itself.
    if (s.tasks != 0) '--jobs=${s.tasks}',
  ];
}

/// The arguments of `mcsm` that delete the layers of the optional option
/// [option] from the game folder [game] and keep [s]'s other chosen options.
List<String> removeOptionArgs(SetupState s, String game, String option) => [
  'game',
  'update',
  '--out=$game',
  '--stop-with-stdin',
  '--migrations-only',
  '--options=${[for (final o in setupOptions())
    if (o.option != option && s.chosenOptions.contains(o.option)) o.option].join(',')}',
  '--remove-options=$option',
  if (s.tasks != 0) '--jobs=${s.tasks}',
];

/// The game folder in the place [folder] that the setup chose.
String gameFolderIn(String folder) {
  final f = folder.endsWith('/')
      ? folder.substring(0, folder.length - 1)
      : folder;
  return '$f/converted/game';
}

/// One run of the tool. [onChange] is called after each line that changed
/// the state and once the tool ends. A season that is ready to balance
/// (`--ask-to-balance`) is balanced once the space check before it passes
/// and [readyToBalance] gives true.
final class ConversionRun {
  ConversionRun({
    required this.progress,
    required this.tool,
    required this.args,
    required this.game,
    required this.log,
    required this.onChange,
    this.environment = const {},
    this.freeBytes = freeDiskBytes,
    this.need,
    this.staged,
    this.readyToBalance,
    this.stopText,
  });

  final ToolLines progress;
  final String tool, game;
  final List<String> args;
  final Map<String, String> environment;

  /// The file that gets every line of the tool.
  final File log;
  final void Function() onChange;
  final Future<int?> Function(String path) freeBytes;

  /// The most space that the rest of the conversion needs with nothing
  /// staged (`spaceNeed`), null for a run that checks no space.
  final int Function()? need;

  /// The bytes that the tool's staging holds now, which [need] already
  /// counts.
  final Future<int> Function()? staged;

  /// Returns true when the season, `s1` or `s2`, may be balanced now. It
  /// may wait, such as for an episode of the season in play to end.
  final Future<bool> Function(String season)? readyToBalance;

  /// Gives the words of a stop of a run that is not a conversion from the
  /// stop's kind, the reason why the tool did not start and the tool's last
  /// error line. Null gives the conversion's words ([stopMessage]).
  final String Function(StopKind kind, String reason, String? error)? stopText;

  Process? _process;

  /// The job that holds the tool and the processes that it starts, on
  /// Windows.
  ProcessJob? _job;
  IOSink? _log;
  final _last = <String>[];
  bool _pauseAsked = false, _stopAsked = false;

  /// The tool's last error line, kept apart from [_last] as a stack trace
  /// after it is longer than the lines kept.
  String? _error;
  bool _unhandled = false;

  /// The tool runs.
  bool get running => _process != null;

  /// The tool was ended by Pause.
  bool paused = false;

  /// Pause was asked, and the tool ends when its next step starts.
  bool get pausing => _pauseAsked;

  /// The words of the stop, when the tool ended on a failure.
  String? stopped;

  /// The tool's last lines, the last one last.
  List<String> get lastLines => List.unmodifiable(_last);

  /// Starts the tool. Returns when it has ended.
  Future<void> run() async {
    log.parent.createSync(recursive: true);
    _log = log.openWrite(
      mode: FileMode.append,
    )..writeln('# ${DateTime.now().toIso8601String()} $tool ${args.join(' ')}');
    final Process p;
    try {
      p = await Process.start(tool, args, environment: environment);
    } on ProcessException catch (e) {
      _stop(StopKind.toolMissing, reason: e.message);
      await _end();
      return;
    }
    _process = p;
    _job = ProcessJob.of(p.pid);
    Future<void> lines(Stream<List<int>> s) async {
      await for (final l
          in s.transform(utf8.decoder).transform(const LineSplitter())) {
        await _line(l);
      }
    }

    final read = [lines(p.stdout), lines(p.stderr)];
    final code = await p.exitCode;
    await Future.wait(read);
    _process = null;
    _job?.close();
    _job = null;
    if (progress.finished) {
      // Done.
    } else if (_pauseAsked) {
      paused = true;
    } else if (stopped == null && !_stopAsked) {
      final kind = stopKindOf(code, _last);
      var free = 0;
      if (kind == StopKind.diskFull) {
        free = await _left() - (await freeBytes(game) ?? 0);
      }
      _stop(
        kind,
        freeNeeded: free,
        reason: _reason(
          _last.lastWhere(
            (l) => l.contains('ProcessException') || l.contains('not found'),
            orElse: () => 'code $code',
          ),
        ),
      );
    }
    await _end();
  }

  Future<void> _end() async {
    await _log?.flush();
    await _log?.close();
    _log = null;
    onChange();
  }

  Future<void> _line(String l) async {
    _log?.writeln(l);
    // The Dart VM prints `Unhandled exception:` and the error on the next
    // line.
    if (l.startsWith('Unhandled exception:')) {
      _unhandled = true;
      final rest = l.substring('Unhandled exception:'.length).trim();
      if (rest.isNotEmpty) _error = rest;
    } else if (_unhandled && l.trim().isNotEmpty) {
      _unhandled = false;
      if (!l.startsWith('#')) _error = l.trim();
    } else if (errorOf(l) case final e?) {
      _error = e;
    }
    _last.add(l);
    if (_last.length > 20) _last.removeAt(0);
    if (_ready.firstMatch(l) case final m?) unawaited(_answer(m[1]!));
    final before = progress.current;
    if (!progress.take(l)) return;
    final now = progress.current;
    if (now != before && now != null && l.endsWith(' slicing')) {
      // Pause ends the tool once the step in work is done and the next one
      // starts. A new episode first needs its space.
      if (_pauseAsked) return _kill();
      if (await _short(now)) return;
    } else if (_pauseAsked && l.startsWith('progress: ')) {
      return _kill();
    }
    onChange();
  }

  static final _ready = RegExp(r'^(s[12]): ready to balance$');

  /// Lets the tool balance [season] when the space check passes and
  /// [readyToBalance] allows it.
  Future<void> _answer(String season) async {
    if (await _short(season)) return;
    if (!(await readyToBalance?.call(season) ?? true)) return;
    _process?.stdin.writeln('balance $season');
  }

  /// The space that the rest of the conversion needs beside what its
  /// staging holds now.
  Future<int> _left() async =>
      (need?.call() ?? 0) - (await staged?.call() ?? 0);

  /// Stops the tool before [overlay], an episode's or a season's balance,
  /// when the game folder's disk lacks the space that the rest of the
  /// conversion needs.
  Future<bool> _short(String overlay) async {
    if (need == null || !_named.hasMatch(overlay)) return false;
    final bytes = await _left();
    final free = await freeBytes(game);
    if (free == null || free >= bytes) return false;
    stopped = spaceMessage(game, free, bytes);
    progress.stop(stopped!);
    _kill();
    return true;
  }

  void _stop(StopKind kind, {String reason = '', int freeNeeded = 0}) {
    if (stopText case final words?) {
      stopped = words(kind, reason, _error);
      progress.stop(stopped!);
      return;
    }
    final now = progress.current;
    final e = now != null && _named.hasMatch(now) ? now : progress.first;
    // A disk that filled although the rule found room lost space to another
    // program. One more run's staging is the least to free.
    final season = int.parse(e.startsWith('s') ? e[1] : e[2]);
    stopped = stopMessage(
      kind,
      e.startsWith('s') ? e : e.substring(0, 5),
      freeNeeded: max(freeNeeded, seasonEstimate(season).stagingBytes!),
      disk: game,
      reason: reason,
      error: _error,
    );
    progress.stop(stopped!);
  }

  /// Ends the tool and every process that it started.
  void _kill() {
    if (_job case final job?) {
      job.terminate();
    } else {
      _process?.kill();
    }
  }

  /// An episode's overlay, such as `ep101_female`, or a season's, whose
  /// balance the space check and a stop name.
  static final _named = RegExp(r'^(ep\d{3}|s[12]$)');

  /// The part of a tool's line that says what did not start, without its
  /// command's name and its advice to a developer.
  static String _reason(String line) {
    var r = line.split(';').first.trim();
    final colon = r.indexOf(': ');
    if (colon > 0 && !r.substring(0, colon).contains(' ')) {
      r = r.substring(colon + 2);
    }
    return r;
  }

  /// Ends the tool after the step in work.
  void pause() {
    if (_pauseAsked) return;
    _pauseAsked = true;
    onChange();
  }

  /// Ends the tool now.
  void stop() {
    _stopAsked = true;
    _kill();
  }
}

/// The setup's record of a conversion in `setup.json` of the data folder:
/// the choices and each episode's state, kept until the game is converted.
final class SetupJournal {
  SetupJournal(this.file);

  final File file;

  /// The record, or null when none is kept.
  Map<String, Object?>? read() {
    try {
      final j = jsonDecode(file.readAsStringSync());
      return j is Map<String, Object?> ? j : null;
    } on Object {
      return null;
    }
  }

  /// A conversion is recorded and did not finish.
  bool get unfinished => switch (read()) {
    null => false,
    final j => j['finished'] != true,
  };

  /// Writes [s]'s choices, the state of each episode and the [pace]'s
  /// measured minutes and their minutes of `overlayMinutes`.
  void write(
    SetupState s, {
    bool finished = false,
    ({double minutes, double base}) pace = (minutes: 0, base: 0),
  }) {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp')
      ..writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert({
          'folder': s.folder,
          'seasons': s.seasons.name,
          'options': [
            for (final o in setupOptions())
              if (s.chosenOptions.contains(o.option)) o.option,
          ],
          'tasks': s.tasks,
          'installs': {
            for (final MapEntry(:key, :value) in s.installs.entries)
              if (value.report case final r?) seasonIdOf(key): r.dir,
          },
          'episodes': {
            for (final e in s.conversion.episodes)
              e.overlay: e.state != ConvertState.done && e.playable
                  ? 'playable'
                  : e.state.name,
          },
          'spent': s.conversion.spent.inSeconds,
          'paceMinutes': pace.minutes,
          'paceBase': pace.base,
          'finished': finished,
        }),
      );
    replaceFile(tmp.path, file.path);
  }
}
