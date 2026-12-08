@TestOn('!windows')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations, gameFormat;
import 'package:mcsm_tool/src/commands/game_command.dart';
import 'package:mcsm_tool/src/commands/game_update_command.dart';
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_season_balance.dart';
import 'package:mcsm_tool/src/game/game_update.dart' show cookedNames;
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// The runs of a first conversion of both seasons with several runs at
/// once, through a stand-in for the runs of the tool: S2's first episode
/// takes long, S1's runs are short.
final _declared = GameSlices(gameDeclarations());

void main() {
  late Directory tmp;
  late String game, installs, templates, log;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_update_order');
    game = '${tmp.path}/game';
    installs = '${tmp.path}/installs';
    templates = '${tmp.path}/templates';
    log = '${tmp.path}/runs.log';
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
    // Each overlay as a run makes it, its cooked records newer than its
    // files.
    void write(String rel, String text, DateTime time) =>
        (File('$templates/$rel')..parent.createSync(recursive: true))
          ..writeAsStringSync(text)
          ..setLastModifiedSync(time);
    final made = DateTime(2026), cooked = DateTime(2026, 2);
    for (final season in const ['s1', 's2']) {
      write(
        '$season/metadata.yml',
        metadataText('$season.', format: gameFormat),
        made,
      );
      write('$season.season', season, made);
    }
    for (final s in [..._declared.slices, ..._declared.options]) {
      write('${s.name}.season', s.season, made);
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
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// The stand-in tool. A run notes its start and end in the log with the
  /// season's mark at its start. A new season's run makes the season and its
  /// first episode, S2's after [slowDelay] seconds. An episode's run makes the
  /// episode and its female overlay. A balance notes itself.
  List<String> standIn({String slowDelay = '1.5', bool firstFails = false}) {
    final script = File('${tmp.path}/tool.sh')
      ..writeAsStringSync('''
game=$game; t=$templates; log=$log
name=""; season=""; balance=""
for a in "\$@"; do
  case "\$a" in
    --slice=*) name=\${a#--slice=} ;;
    --season=*) season=\${a#--season=} ;;
    --balance-only) balance=1 ;;
  esac
done
if [ -n "\$balance" ]; then
  echo "balance \$season" >> \$log
  echo "progress: 0/1 \$season balancing reading"
  echo "\$season: balanced"
  exit 0
fi
run=\${name:-\$season}
of=\$(cat \$t/\$run.season)
# A run of an episode names its own season and no other.
if [ -n "\$name" ] && [ "\$season" != "\$of" ]; then echo "season \$run \$season" >> \$log; fi
if grep -q 'unbalanced: true' \$game/\$of/metadata.yml 2>/dev/null; then mark=1; else mark=0; fi
echo "start \$run \$mark" >> \$log
echo "progress: 0/1 \$run slicing"
make() { mkdir -p \$game; cp -Rp \$t/\$1 \$game/; }
if [ -z "\$name" ]; then
  [ "\$season" = s2 ] && sleep $slowDelay || sleep 0.1
  ${firstFails ? 'if [ "\$season" = s1 ]; then echo "end s1" >> \$log; exit 1; fi' : ''}
  make \$season
  [ "\$season" = s1 ] && make ep101_male || make ep201_male
else
  sleep 0.1
  make \$name
  base=\${name%_male}
  [ "\$base" != "\$name" ] && [ -d \$t/\${base}_female ] && make \${base}_female
fi
echo "end \$run" >> \$log
''');
    return ['sh', script.path];
  }

  Future<(int, String)> update(List<String> cmd) async {
    GameUpdateCommand.command = cmd;
    addTearDown(() => GameUpdateCommand.command = null);
    final out = StringBuffer();
    final code =
        await (CommandRunner<int>(
          'mcsm',
          '',
        )..addCommand(GameCommand(out, (a) async => 1))).run([
          'game',
          'update',
          '--out=$game',
          '--repo=${tmp.path}',
          '--installs=$installs',
          '--jobs=4',
        ]);
    return (code!, '$out');
  }

  List<String> lines() => File(log).readAsLinesSync();
  int at(String line) => lines().indexWhere((l) => l.startsWith(line));

  test("each season's later runs start once its own first episode is made, "
      'and each season is balanced once its runs end', () async {
    final (code, out) = await update(standIn());
    expect(code, 0, reason: out);
    final runs = lines();
    expect(runs.where((l) => l.startsWith('season ')), isEmpty);
    // The first episodes go first.
    expect(runs.take(2).toSet(), {'start s1 0', 'start s2 0'}, reason: out);
    final laterOne = [
      for (final s in _declared.slices)
        if (s.season == 's1' && s.name != 'ep101_male') s.name,
      'ep101_female',
    ];
    final laterTwo = [
      for (final s in _declared.slices)
        if (s.season == 's2' && s.name != 'ep201_male') s.name,
      'ep201_female',
    ];
    for (final n in laterOne) {
      // After S1 is made and marked, and S2's first episode does not hold
      // it back.
      expect(at('start $n'), greaterThan(at('end s1')), reason: n);
      expect(runs[at('start $n')], 'start $n 1', reason: n);
    }
    expect(
      at('start ep102_male'),
      lessThan(at('end s2')),
      reason: runs.join('\n'),
    );
    for (final n in laterTwo) {
      expect(at('start $n'), greaterThan(at('end s2')), reason: n);
    }
    // S1's balance comes beside S2's runs, once S1's runs ended.
    final endsOne = [for (final n in laterOne) at('end $n')];
    expect(
      at('balance s1'),
      greaterThan(endsOne.reduce((a, b) => a > b ? a : b)),
    );
    expect(at('balance s1'), lessThan(at('end s2')), reason: runs.join('\n'));
    final endsTwo = [for (final n in laterTwo) at('end $n')];
    expect(
      at('balance s2'),
      greaterThan(endsTwo.reduce((a, b) => a > b ? a : b)),
    );
    // At most four runs at once.
    var running = 0, most = 0;
    for (final l in runs) {
      if (l.startsWith('start ')) running++;
      if (l.startsWith('end ')) running--;
      if (running > most) most = running;
    }
    expect(most, lessThanOrEqualTo(4));
    expect(out, contains('game: up to date'));
  });

  test('a new season whose first episode fails makes none of its runs, and '
      "the other season's go on", () async {
    final (code, out) = await update(
      standIn(slowDelay: '0.2', firstFails: true),
    );
    expect(code, 1);
    final runs = lines();
    expect(runs.where((l) => l.startsWith('start ep1')), isEmpty);
    expect(out, contains('ep102_male: not made, as s1 was not made'));
    expect(runs, contains('end ep205_male'));
    expect(runs, contains('balance s2'));
    expect(runs, isNot(contains('balance s1')));
    expect(isUnbalanced(game, 's1'), isFalse);
  });
}
