import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/setup/setup_conversion.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart' show setupSpace;
import 'package:mcsm_player/src/app/setup/setup_progress.dart';

import 'setup_fixtures.dart';

/// The lines of a tool that makes Ep101 and its female Jesse, then Ep102.
const _good = [
  'progress: 1/4 ep101_male slicing',
  'progress: 1/4 ep101_male cooking',
  'progress: 1/4 ep101_male cooking programs',
  'progress: cook ep101_male graphics 2968/4829',
  'progress: 1/4 ep101_male putting in place',
  'ep101_male: made at abcd1234',
  'progress: 2/4 ep101_female slicing',
  'ep101_female: made at abcd1234',
  'progress: 3/4 ep102_male slicing',
];

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_conversion'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// A fake `mcsm` that prints [lines], sleeping [sleep] seconds between
  /// them, then exits with [code].
  String tool(List<String> lines, {int code = 0, double sleep = 0}) {
    final f = File('${tmp.path}/mcsm')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'echo "\$@" > ${tmp.path}/args.txt\n'
        '${[for (final l in lines) "echo '$l'${sleep > 0 ? '; sleep $sleep' : ''}"].join('\n')}\n'
        'exit $code\n',
      );
    Process.runSync('chmod', ['+x', f.path]);
    return f.path;
  }

  ConversionRun run(
    String exe, {
    int? free,
    int jobs = 1,
    int staged = 0,
    void Function(ConversionRun)? onLine,
    Future<bool> Function(String season)? readyToBalance,
  }) {
    late final ConversionRun r;
    final p = ToolProgress(
      plannedEpisodes(const [1]),
      options: const ['female'],
    );
    r = ConversionRun(
      progress: p,
      tool: exe,
      args: const ['game', 'update'],
      game: '${tmp.path}/game',
      log: File('${tmp.path}/logs/setup.log'),
      onChange: () => onLine?.call(r),
      freeBytes: (_) async => free,
      need: () => spaceNeed(p.episodes.values.toList(), jobs: jobs),
      staged: () async => staged,
      readyToBalance: readyToBalance,
    );
    return r;
  }

  test('the arguments of the chosen seasons and Jesses', () {
    expect(conversionArgs(found, '/g'), [
      'game',
      'update',
      '--out=/g',
      '--stop-with-stdin',
      '--ask-to-balance',
      '--s1=$home/Games/Heroic/Minecraft Story Mode',
      '--s2=${found.installs[2]!.report!.dir}',
      '--options=female',
    ]);
    final one = found.copyWith(
      seasons: SetupSeasons.only(1),
      options: const {},
    );
    expect(conversionArgs(one, '/g'), [
      'game',
      'update',
      '--out=/g',
      '--stop-with-stdin',
      '--ask-to-balance',
      '--s1=$home/Games/Heroic/Minecraft Story Mode',
      '--season=s1',
      '--options=',
    ]);
    // A count chosen in Parallel Tasks goes to the tool; Auto leaves it to
    // the tool's own default.
    expect(conversionArgs(one.copyWith(tasks: 2), '/g').last, '--jobs=2');
    expect(
      conversionArgs(found, '/g').any((a) => a.startsWith('--jobs')),
      isFalse,
    );
    expect(found.copyWith(cores: 16, freeMemoryGb: 40).autoTasks, 15);
    expect(found.copyWith(cores: 10, freeMemoryGb: 8).autoTasks, 3);
    expect(gameFolderIn('/data/'), '/data/converted/game');
  });

  test("the Game tab's Add and Remove of the female Jesse pass her option", () {
    final male = found.copyWith(options: const {});
    // Add converts the chosen seasons with her option.
    expect(
      conversionArgs(male.copyWith(options: {'female'}), '/g'),
      contains('--options=female'),
    );
    // Remove deletes her layers alone and keeps the other options.
    expect(removeOptionArgs(found, '/g', 'female'), [
      'game',
      'update',
      '--out=/g',
      '--stop-with-stdin',
      '--migrations-only',
      '--options=',
      '--remove-options=female',
    ]);
    expect(
      removeOptionArgs(found.copyWith(tasks: 3), '/g', 'female').last,
      '--jobs=3',
    );
  });

  test('the lines move each episode through its steps', () async {
    final p = ToolProgress(
      plannedEpisodes(const [1]),
      options: const ['female'],
    );
    for (final l in _good.take(4)) {
      p.take(l);
    }
    final ep = p.episodes['ep101']!;
    expect(ep.base.step, ConvertStep.graphics);
    expect((ep.base.done, ep.base.total), (2968, 4829));
    expect(
      ep.base.progress,
      closeTo(
        stepStart[ConvertStep.graphics]! +
            (stepEnd(ConvertStep.graphics) - stepStart[ConvertStep.graphics]!) *
                2968 /
                4829,
        1e-9,
      ),
    );
    expect(ep.progress, closeTo(ep.base.progress / 2, 1e-9));
    expect(ep.playable, isFalse);
    p.take(_good[5]);
    expect(p.episodes['ep101']!.playable, isTrue);
    expect(p.episodes['ep101']!.options['female']!.state, ConvertState.waiting);
    p.take(_good[7]);
    expect(p.episodes['ep101']!.state, ConvertState.done);
    p.take(_good[8]);
    expect(p.current, 'ep102_male');
    final r = run(tool([..._good, 'game: up to date at abcd1234']));
    await r.run();
    expect(r.progress.finished, isTrue);
    expect(r.stopped, isNull);
    expect(
      (r.progress as ToolProgress).episodes.values.every(
        (e) => e.state == ConvertState.done,
      ),
      isTrue,
    );
    expect(
      File('${tmp.path}/logs/setup.log').readAsStringSync(),
      contains('ep101_male: made at'),
    );
  });

  test('a full disk stops with the space to free', () async {
    final r = run(
      tool([
        'progress: 1/4 ep103_male slicing',
        'FileSystemException: Cannot write file, path = x '
            '(OS Error: No space left on device, errno = 28)',
      ], code: 255),
    );
    await r.run();
    expect(
      r.stopped,
      'Episode 3 stopped. The disk is full. Free 28 GB on ${tmp.path}/game, '
      'then choose Continue. The episodes converted so far are kept.',
    );
    final ep103 = (r.progress as ToolProgress).episodes['ep103']!;
    expect(ep103.state, ConvertState.stopped);
    expect(ep103.message, startsWith('Episode 3 stopped. The disk is full.'));
  });

  test('a tool killed for memory says so', () async {
    final r = run(tool(['progress: 1/4 ep102_male slicing'], code: 137));
    await r.run();
    expect(
      r.stopped,
      startsWith('Episode 2 stopped. The computer ran out of memory.'),
    );
  });

  test('a moved install and a missing tool have their own words', () async {
    final moved = run(
      tool(['game: --s1 gives /gone, which holds no s1 install.'], code: 1),
    );
    await moved.run();
    expect(
      moved.stopped,
      'Season One is no longer where it was installed. Choose its folder '
      'again on the Games tab.',
    );
    final missing = run('${tmp.path}/nothing');
    await missing.run();
    expect(
      missing.stopped,
      startsWith(
        'Season One, Episode 1 could not be converted. A part of Lectern did not start (',
      ),
    );
  });

  test('a missing impellerc says which part did not start', () async {
    final r = run(
      tool([
        'progress: 1/4 ep101_male cooking programs',
        'cook: impellerc not found; set PRISMARINE_IMPELLERC or run '
            'prismarine build once',
      ], code: 1),
    );
    await r.run();
    expect(
      r.stopped,
      'Season One, Episode 1 could not be converted. A part of Lectern did '
      'not start (impellerc not found). Install Lectern again.',
    );
  });

  test('a crash it does not know shows its error, never a stack frame', () async {
    final r = run(
      tool([
        'progress: 1/4 ep101_male graphics 2/90',
        'Unhandled exception:',
        'Bad state: the shader cook of ep101 failed',
        for (var i = 0; i < 19; i++)
          '#$i      main (file:///Users/runner/work/lectern/lectern/tools/mcsm/bin/mcsm.dart:10)',
      ], code: 255),
    );
    await r.run();
    expect(
      r.stopped,
      'Episode 1 stopped with the error "Bad state: the shader cook of ep101 '
      'failed". Show Log has the details.',
    );
    final quiet = run(
      tool([
        'progress: 1/4 ep102_male slicing',
        '#18      main (file:///Users/runner/work/lectern/mcsm.dart:10)',
        'game: 1 not made',
      ], code: 1),
    );
    await quiet.run();
    expect(
      quiet.stopped,
      'Episode 2 stopped. The conversion tool ended with an error. Show Log '
      'has the details.',
    );
    expect(errorOf('#3 main (file:///x.dart:1)'), isNull);
    expect(
      errorOf('FormatException: bad header'),
      'FormatException: bad header',
    );
  });

  test('Pause ends the tool when the next step starts', () async {
    final r = run(
      tool([
        'progress: 1/4 ep101_male slicing',
        'progress: 1/4 ep101_male cooking',
        'progress: 1/4 ep101_male cooking programs',
        'game: up to date at x',
      ], sleep: 0.5),
      onLine: (r) {
        if (r.progress.current == 'ep101_male' && !r.paused) r.pause();
      },
    );
    await r.run().timeout(const Duration(seconds: 10));
    expect(r.paused, isTrue);
    expect(r.stopped, isNull);
    expect(r.progress.finished, isFalse);
  });

  test('an episode without the space it needs stops before it', () async {
    final r = run(
      tool([
        'progress: 1/4 ep101_male slicing',
        'progress: 1/4 ep101_male cooking',
      ], sleep: 1),
      free: 2000000000,
    );
    await r.run().timeout(const Duration(seconds: 10));
    expect(
      r.stopped,
      'The disk of ${tmp.path}/game has 2 GB free, and the rest of the '
      'conversion needs 28 GB. Free some space, then choose Continue.',
    );
  });

  /// A fake `mcsm` whose balance of Season One waits for its answer on the
  /// standard input and prints it.
  String asking() {
    final f = File('${tmp.path}/mcsm')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'echo "s1: ready to balance"\n'
        'read answer\n'
        'echo "got \$answer"\n'
        'echo "s1: balanced"\n'
        'echo "game: up to date at x"\n',
      );
    Process.runSync('chmod', ['+x', f.path]);
    return f.path;
  }

  test('a balance starts once the setup allows it', () async {
    var asked = <String>[];
    final r = run(
      asking(),
      free: 1 << 50,
      readyToBalance: (s) async {
        asked = [...asked, s];
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return true;
      },
    );
    await r.run().timeout(const Duration(seconds: 10));
    expect(asked, ['s1']);
    expect(r.lastLines, contains('got balance s1'));
    expect(r.progress.finished, isTrue);
  });

  test('a balance without the space it needs stops before it', () async {
    final r = run(asking(), free: 1000000000);
    await r.run().timeout(const Duration(seconds: 10));
    expect(r.stopped, contains('the rest of the conversion needs'));
    expect(r.lastLines, isNot(contains('got balance s1')));
  });

  test('the check agrees with Space While Converting', () async {
    // Season One for both Jesses with 2 tasks.
    final s = found.copyWith(seasons: SetupSeasons.only(1), tasks: 2);
    final peak = setupSpace(s).peak;
    final lines = ['progress: 1/4 ep101_male slicing', 'game: up to date at x'];
    final short = run(tool(lines), free: peak - 1, jobs: 2);
    await short.run().timeout(const Duration(seconds: 10));
    expect(short.stopped, contains('the rest of the conversion needs'));
    final enough = run(tool(lines), free: peak, jobs: 2);
    await enough.run().timeout(const Duration(seconds: 10));
    expect(enough.stopped, isNull);
    // A continued conversion counts what is left, less what is staged.
    final later = run(
      tool(['progress: 3/4 ep103_male slicing', 'game: up to date at x']),
      free: peak ~/ 2,
      jobs: 2,
      staged: peak,
    );
    await later.run().timeout(const Duration(seconds: 10));
    expect(later.stopped, isNull);
  });

  test('the journal keeps the choices and the episodes', () {
    final j = SetupJournal(File('${tmp.path}/setup.json'));
    expect(j.read(), isNull);
    j.write(converting);
    final r = j.read()!;
    expect(r['options'], ['female']);
    expect((r['episodes']! as Map)['ep101'], 'done');
    expect((r['episodes']! as Map)['ep201'], 'converting');
    expect(r['finished'], isFalse);
  });

  test('stop words name the season and the episode', () {
    expect(
      stopKindOf(0, const ['ProcessException: impellerc']),
      StopKind.toolMissing,
    );
    expect(stopKindOf(1, const ['Exhausted heap space']), StopKind.memory);
    expect(
      stopMessage(StopKind.toolMissing, 'ep201', reason: 'impellerc'),
      'Season Two, Episode 1 could not be converted. A part of Lectern did '
      'not start (impellerc). Install Lectern again.',
    );
  });
}
