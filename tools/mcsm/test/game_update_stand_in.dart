// A stand-in for the runs of the tool that `mcsm game update` starts with
// several tasks. It keeps the order of each run's steps on the disk as the
// tool does, so a stop at any point leaves what a stop of the tool leaves.
// Each run notes its steps in a log, with the season's mark and whether its
// episode's slice was staged.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations, gameFormat;
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_update.dart';
import 'package:mcsm_tool/src/game/run_priority.dart';
import 'package:telltale/testing.dart';

/// The base game's slices and options.
final standInSlices = GameSlices(gameDeclarations());

/// The folders of one conversion through the stand-in, under [root].
final class StandIn {
  StandIn(
    this.root, {
    this.slowSeason = '4',
    this.firstFails = false,
    this.slowStage = '0',
    this.failsPut = '',
  }) {
    for (final (season, exe, prefix) in [
      ('s1', 'GameApp.exe', 'MCSM_'),
      ('s2', 'Minecraft2.exe', 'MC2_'),
    ]) {
      Directory('$installs/$season/Archives').createSync(recursive: true);
      File('$installs/$season/$exe').writeAsBytesSync(const [0x4D, 0x5A]);
      File(
        '$installs/$season/Archives/${prefix}pc_Boot_data.ttarch2',
      ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    }
    _templates();
    File(script).writeAsStringSync(_script());
  }

  final String root;

  /// The seconds of S2's first episode.
  final String slowSeason;

  /// S1's first episode fails.
  final bool firstFails;

  /// The seconds that a stage takes beyond its slice.
  final String slowStage;

  /// The episode whose put in place fails after its metadata.yml, as a
  /// failed mergeEpisode leaves it.
  final String failsPut;

  String get game => '$root/game';
  String get installs => '$root/installs';
  String get templates => '$root/templates';
  String get staging => '$root/staging';
  String get log => '$root/runs.log';
  String get pids => '$root/pids';
  String get script => '$root/tool.sh';

  List<String> get command => ['sh', script];

  List<String> lines() =>
      File(log).existsSync() ? File(log).readAsLinesSync() : const [];

  int at(String line) => lines().indexWhere((l) => l.startsWith(line));

  void _templates() {
    void write(String rel, String text, DateTime time) =>
        (File('$templates/$rel')..parent.createSync(recursive: true))
          ..writeAsStringSync(text)
          ..setLastModifiedSync(time);
    final made = DateTime(2026), cooked = DateTime(2026, 2);
    for (final season in const ['s1', 's2']) {
      write(
        '$season/metadata.yml',
        // The season holds no file. Its content id is the empty text's.
        metadataText(
          '$season.',
          format: gameFormat,
          contents: 'e3b0c44298fc1c14',
        ),
        made,
      );
      write('$season.season', season, made);
    }
    final ins = {'s1': '$installs/s1', 's2': '$installs/s2'};
    for (final s in [...standInSlices.slices, ...standInSlices.options]) {
      write('${s.name}.season', s.season, made);
      // The metadata.yml of an overlay that is started and not yet made.
      write(
        '${s.name}.start.yml',
        metadataText('${s.name}.', dependencies: [s.season]),
        made,
      );
      write(
        '${s.name}.ok',
        stagedRecord(s, installs: ins, intoArchive: true, commit: ''),
        made,
      );
      write(
        '${s.name}/metadata.yml',
        metadataText(
          '${s.name}.',
          dependencies: [s.season],
          provenance: const [(at: 'abc12345', step: 'made')],
          format: gameFormat,
        ),
        made,
      );
      write('${s.name}/manifest.json', '{}', made);
      for (final k in cookedNames) {
        write('${s.name}/cooked/$k.json', '{}', cooked);
      }
    }
  }

  String _script() =>
      '''
game=$game; t=$templates; log=$log; st=$staging; pids=$pids
mkdir -p \$pids; echo \$\$ > \$pids/\$\$
trap 'rm -f \$pids/\$\$' EXIT
name=""; season=""; balance=""; stage=""
for a in "\$@"; do
  case "\$a" in
    --slice=*) name=\${a#--slice=} ;;
    --season=*) season=\${a#--season=} ;;
    --balance-only) balance=1 ;;
    --stage) stage=1 ;;
  esac
done
if [ -n "\$balance" ]; then
  echo "balance \$season" >> \$log
  echo "progress: 0/1 \$season balancing reading"
  sleep 0.3
  grep -v 'unbalanced: true' \$game/\$season/metadata.yml > \$game/\$season/metadata.yml.new
  mv \$game/\$season/metadata.yml.new \$game/\$season/metadata.yml
  echo "end balance \$season" >> \$log
  echo "\$season: balanced"
  exit 0
fi
run=\${name:-\$season}
of=\$(cat \$t/\$run.season)
# A run of an episode names its own season and no other.
if [ -n "\$name" ] && [ "\$season" != "\$of" ]; then echo "season \$run \$season" >> \$log; fi
if grep -q 'unbalanced: true' \$game/\$of/metadata.yml 2>/dev/null; then mark=1; else mark=0; fi
slices=\$st/\$of/slices
# A slice is staged as a folder, and its mark comes once it is whole.
stage() {
  rm -f \$slices/\$1.made.ok; rm -rf \$slices/\$1
  mkdir -p \$slices/\$1
  echo "slicing \$1" >> \$log
  echo "progress: 0/1 \$1 slicing"
  sleep 0.3
  cp \$t/\$1.ok \$slices/\$1.made.ok
}
staged() { [ -f \$slices/\$1.made.ok ] && [ "\$(cat \$slices/\$1.made.ok)" = "\$(cat \$t/\$1.ok)" ]; }
# An overlay is started, written beside its folder, metadata.yml last, and
# swapped in, as mergeEpisode does.
put() {
  mkdir -p \$game/\$1; [ -f \$game/\$1/metadata.yml ] || cp \$t/\$1.start.yml \$game/\$1/metadata.yml
  echo "mid \$1" >> \$log
  [ "\$1" = "$failsPut" ] && { echo "put \$1 failed" >> \$log; exit 1; }
  sleep 0.1
  rm -rf \$game/\$1.next; mkdir -p \$game/\$1.next
  cp -Rp \$t/\$1/manifest.json \$t/\$1/cooked \$game/\$1.next/
  cp -p \$t/\$1/metadata.yml \$game/\$1.next/
  mv \$game/\$1 \$game/\$1.old; mv \$game/\$1.next \$game/\$1; rm -rf \$game/\$1.old
  rm -f \$slices/\$1.made.ok; rm -rf \$slices/\$1
}
if [ -n "\$stage" ]; then
  echo "stage-start \$run" >> \$log
  echo "stage-pid \$run \$\$" >> \$log
  stage \$run
  sleep $slowStage
  echo "progress: 0/1 \$run staged"
  echo "stage-end \$run" >> \$log
  exit 0
fi
if staged \$run; then was=1; else was=0; fi
echo "start \$run \$mark \$was" >> \$log
if [ -z "\$name" ]; then
  [ "\$season" = s2 ] && sleep $slowSeason || sleep 0.6
  ${firstFails ? 'if [ "\$season" = s1 ]; then echo "end s1" >> \$log; exit 1; fi' : ''}
  mkdir -p \$game; cp -Rp \$t/\$season \$game/
  [ "\$season" = s1 ] && first=ep101_male || first=ep201_male
  cp -Rp \$t/\$first \$game/
else
  staged \$name || stage \$name
  put \$name
  f=\${name%_male}_female
  if [ "\$f" != "\${name}_female" ] && [ -d \$t/\$f ] && [ ! -f \$game/\$f/manifest.json ]; then
    stage \$f; put \$f
  fi
fi
echo "end \$run" >> \$log
''';

  /// Runs `game update` with [jobs] runs at once through the stand-in and
  /// [priority]. Returns its exit code and output.
  Future<(int, String)> update({
    int jobs = 4,
    RunPriority priority = const NoPriority(),
    List<String> args = const [],
  }) async {
    GameUpdateCommand.command = command;
    GameUpdateCommand.staging = staging;
    GameUpdateCommand.priority = priority;
    final out = StringBuffer();
    try {
      final code =
          await (CommandRunner<int>(
            'mcsm',
            '',
          )..addCommand(GameCommand(out, (a) async => 1))).run([
            'game',
            'update',
            '--out=$game',
            '--repo=$root',
            '--installs=$installs',
            '--jobs=$jobs',
            ...args,
          ]);
      return (code!, '$out');
    } finally {
      GameUpdateCommand.command = null;
      GameUpdateCommand.staging = null;
      GameUpdateCommand.priority = RunPriority.system;
    }
  }

  /// Runs [update] on an isolate of its own and kills it with the runs that
  /// it started once the log holds a line that starts with [line], as a
  /// stop of the tool would. Returns whether the line came within a minute.
  Future<bool> stopAt(String line) async {
    final exit = ReceivePort();
    final iso = await Isolate.spawn(_run, (
      root,
      slowSeason,
      firstFails,
    ), onExit: exit.sendPort);
    final end = DateTime.now().add(const Duration(minutes: 1));
    var seen = false;
    while (DateTime.now().isBefore(end)) {
      if (lines().any((l) => l.startsWith(line))) {
        seen = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    iso.kill(priority: Isolate.immediate);
    await exit.first.timeout(const Duration(seconds: 10));
    exit.close();
    // The runs end with the tool that started them. A run that started just
    // before the stop notes its process a moment later, so the sweep goes on
    // until a second passes without one.
    var quiet = 0;
    while (quiet < 10) {
      final left = Directory(pids).existsSync()
          ? Directory(pids).listSync()
          : const <FileSystemEntity>[];
      for (final f in left) {
        _killTree(int.parse(baseName(f.path)));
        // A run that ended by itself meanwhile deleted its own file.
        if (f.existsSync()) f.deleteSync();
      }
      quiet = left.isEmpty ? quiet + 1 : 0;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return seen;
  }

  /// Kills [pid] and the commands that it started, such as a `cp` that
  /// would go on writing after the stop.
  static void _killTree(int pid) {
    final rows =
        (Process.runSync('ps', ['-A', '-o', 'pid=,ppid=']).stdout as String)
            .split('\n')
            .map((l) => l.trim().split(RegExp(r'\s+')))
            .where((r) => r.length == 2)
            .map((r) => (int.parse(r[0]), int.parse(r[1])))
            .toList();
    final tree = {pid};
    var grew = true;
    while (grew) {
      grew = false;
      for (final (p, parent) in rows) {
        if (tree.contains(parent) && tree.add(p)) grew = true;
      }
    }
    Process.killPid(pid, ProcessSignal.sigkill);
    for (final p in tree) {
      Process.killPid(p, ProcessSignal.sigkill);
    }
  }

  static Future<void> _run((String, String, bool) args) async {
    final (root, slow, fails) = args;
    await StandIn._(root, slow, fails).update();
  }

  StandIn._(this.root, this.slowSeason, this.firstFails)
    : slowStage = '0',
      failsPut = '';

  static String baseName(String p) => p.substring(p.lastIndexOf('/') + 1);

  /// Each file of the game folder and of the staging's slices with its text,
  /// by its path.
  Map<String, String> files() => {
    for (final dir in [game, staging])
      if (Directory(dir).existsSync())
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File) f.path.substring(root.length): f.readAsStringSync(),
  };
}
