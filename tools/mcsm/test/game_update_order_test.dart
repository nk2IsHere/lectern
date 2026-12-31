@TestOn('!windows')
library;

import 'dart:io';

import 'package:mcsm_tool/src/game/game_season_balance.dart';
import 'package:mcsm_tool/src/game/run_priority.dart';
import 'package:test/test.dart';

import 'game_update_stand_in.dart';

/// The runs of a first conversion of both seasons with several runs at
/// once, through a stand-in for the runs of the tool: S2's first episode
/// takes long, S1's runs are short.
void main() {
  late Directory tmp;
  late StandIn t;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('game_update_order');
    // S2's first episode outlasts S1's runs and its balance.
    t = StandIn(tmp.path, slowSeason: '8');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<String> later(String season, String first) => [
    for (final s in standInSlices.slices)
      if (s.season == season && s.name != first) s.name,
  ];

  test('the first episodes go first, every task works from the start and '
      'each episode is put in place once its season is made', () async {
    final (code, out) = await t.update();
    expect(code, 0, reason: out);
    final runs = t.lines();
    expect(runs.where((l) => l.startsWith('season ')), isEmpty);
    // The first episodes go first, and the two other tasks stage S1's
    // next episodes beside them.
    // The runs start at once and note their start in any order.
    final starts = [
      for (final l in runs)
        if (l.startsWith('start ') || l.startsWith('stage-start ')) l,
    ];
    expect(starts.take(4).toSet(), {
      'start s1 0 0',
      'start s2 0 0',
      'stage-start ep102_male',
      'stage-start ep103_male',
    });
    // An episode is put in place after its season is made and marked. A
    // staged one takes its slice.
    for (final n in [...later('s1', 'ep101_male'), 'ep101_female']) {
      expect(t.at('start $n'), greaterThan(t.at('end s1')), reason: n);
      expect(runs[t.at('start $n')], startsWith('start $n 1'), reason: n);
    }
    expect(runs, contains('start ep102_male 1 1'));
    expect(runs, contains('start ep103_male 1 1'));
    expect(t.at('start ep102_male'), lessThan(t.at('end s2')), reason: '$runs');
    for (final n in [...later('s2', 'ep201_male'), 'ep201_female']) {
      expect(t.at('start $n'), greaterThan(t.at('end s2')), reason: n);
    }
    // S1's balance comes beside S2's runs, once S1's runs ended.
    int last(List<String> names) =>
        names.map((n) => t.at('end $n')).reduce((a, b) => a > b ? a : b);
    expect(t.at('balance s1'), greaterThan(last(later('s1', 'ep101_male'))));
    expect(t.at('balance s1'), lessThan(t.at('end s2')), reason: '$runs');
    expect(t.at('balance s2'), greaterThan(last(later('s2', 'ep201_male'))));
    expect(out, contains('game: up to date'));
    expect(isUnbalanced(t.game, 's1'), isFalse);
    expect(Directory('${t.staging}/s1/slices').listSync(), isEmpty);
  });

  test(
    'a run whose slice it does not make says so and writes nothing',
    () async {
      // A release makes the play slices alone.
      for (final jobs in [1, 4]) {
        final (code, out) = await t.update(
          jobs: jobs,
          args: ['--scope=play', '--slice=adv_forestTreehouse'],
        );
        expect(code, 1, reason: out);
        expect(out, contains('of the scope check'));
        final (other, said) = await t.update(
          jobs: jobs,
          args: ['--season=s1', '--slice=ep201'],
        );
        expect(other, 1, reason: said);
        expect(said, contains('ep201 is a slice of s2'));
      }
      expect(Directory('${t.game}/s1').existsSync(), isFalse);
    },
  );

  test('the stages that run or wait number at most the tasks that the new '
      "seasons' runs leave, and no more than four runs go at once", () async {
    final (code, out) = await t.update();
    expect(code, 0, reason: out);
    var running = 0, most = 0, seasons = 0, stages = 0;
    final waiting = <String>{}, made = <String>{};
    for (final l in t.lines()) {
      final w = l.split(' ');
      final name = w.length > 1 ? w[1] : '';
      switch (w.first) {
        case 'start':
          running++;
          if (name.startsWith('s')) seasons++;
          waiting.remove(name);
        case 'end':
          running--;
          if (name.startsWith('s')) {
            seasons--;
            made.add(name);
          }
        case 'stage-start':
          running++;
          stages++;
        case 'stage-end':
          running--;
          stages--;
          waiting.add(name);
      }
      if (running > most) most = running;
      final held = waiting.where((e) => !made.contains('s${e[2]}')).length;
      expect(stages + held, lessThanOrEqualTo(4 - seasons), reason: l);
    }
    expect(most, lessThanOrEqualTo(4));
  });

  test('a stage beside a new season runs at a lower priority until its own '
      'season is made', () async {
    // S1's stages outlast S1's first episode, and S2's outlast nothing.
    final s = StandIn('${tmp.path}/slow', slowSeason: '8', slowStage: '1.5');
    final (code, out) = await s.update(priority: _Recorded(s.log));
    expect(code, 0, reason: out);
    final runs = s.lines();
    final pids = {
      for (final l in runs.where((l) => l.startsWith('stage-pid ')))
        l.split(' ')[2]: l.split(' ')[1],
    };
    final lowered = [
      for (final l in runs.where((l) => l.startsWith('lower ')))
        pids[l.split(' ')[1]],
    ];
    expect(
      lowered,
      containsAll(['ep102_male', 'ep103_male']),
      reason: runs.join('\n'),
    );
    expect(lowered.length, pids.length);
    for (final l in runs.where((l) => l.startsWith('raise '))) {
      final e = pids[l.split(' ')[1]]!;
      final made = s.at('end s${e[2]}');
      expect(runs.indexOf(l), greaterThan(made), reason: l);
      if (e.startsWith('ep1')) {
        expect(runs.indexOf(l), lessThan(s.at('end s2')), reason: l);
      }
    }
    expect(
      runs
          .where((l) => l.startsWith('raise '))
          .map((l) => pids[l.split(' ')[1]]),
      containsAll(['ep102_male', 'ep103_male']),
    );
  });

  test('a new season whose first episode fails makes none of its runs, and '
      "the other season's go on", () async {
    final f = StandIn('${tmp.path}/fails', slowSeason: '0.2', firstFails: true);
    final (code, out) = await f.update();
    expect(code, 1);
    final runs = f.lines();
    expect(runs.where((l) => RegExp(r'^start ep1').hasMatch(l)), isEmpty);
    expect(out, contains('ep102_male: not made, as s1 was not made'));
    expect(runs, contains('end ep205_male'));
    expect(runs, contains('balance s2'));
    expect(runs, isNot(contains('balance s1')));
    expect(isUnbalanced(f.game, 's1'), isFalse);
  });
}

/// Notes each lowering and raising of a run's priority in the stand-in's
/// log.
final class _Recorded implements RunPriority {
  _Recorded(this.log);
  final String log;
  @override
  List<String> get prefix => const [];
  @override
  Future<void> lower(int pid) async =>
      File(log).writeAsStringSync('lower $pid\n', mode: FileMode.append);
  @override
  Future<void> raise(int pid) async =>
      File(log).writeAsStringSync('raise $pid\n', mode: FileMode.append);
}
