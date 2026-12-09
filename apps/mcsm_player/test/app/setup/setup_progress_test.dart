// The parsers of the tool's lines against real runs of `mcsm game update` in
// `tool_lines/`: the owner's first conversion on 0.2.0, the lines that a run
// of several overlays at once forwards from its children (made by the tool's
// `runEach` with children that print the lines of a single run) and the
// migrations of Season Two, alone and several at once.
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_pages.dart';
import 'package:mcsm_player/src/app/setup/setup_progress.dart';
import 'package:mcsm_player/src/app/setup/setup_texts.dart';
import 'package:mcsm_player/src/app/setup/setup_update.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_fixtures.dart';

final _actions = SetupActions(onTab: (_) {}, onBack: () {});

UiSettingInfo _info(SetupState s, String id) =>
    conversionRows(s, _actions).firstWhere((r) => r.id == id) as UiSettingInfo;

void main() {
  group('a first conversion', () {
    test("the owner's run: Season One made, Season Two's first slicing", () {
      final p = takeAll(
        linesUntil(
          'first_conversion',
          'progress: cook ep101_male graphics 45/90',
        ),
      );
      var ep = p.episodes['ep101']!;
      expect(ep.base.state, ConvertState.converting);
      expect(ep.base.step, ConvertStep.graphics);
      expect((ep.base.done, ep.base.total), (45, 90));
      expect(
        ep.base.progress,
        closeTo(
          stepStart[ConvertStep.graphics]! +
              (stepEnd(ConvertStep.graphics) -
                      stepStart[ConvertStep.graphics]!) *
                  45 /
                  90,
          1e-9,
        ),
      );
      expect(ep.options['female']!.state, ConvertState.waiting);
      expect(p.working, {'ep101_male'});

      takeAll(
        linesUntil('first_conversion', 'progress: 1/28 s1 packing'),
        into: p,
      );
      expect(p.episodes['ep101']!.base.step, ConvertStep.saved);

      takeAll(toolLines('first_conversion'), into: p);
      ep = p.episodes['ep101']!;
      expect(ep.base.isDone, isTrue);
      expect(ep.playable, isTrue);
      expect(ep.options['female']!.state, ConvertState.waiting);
      expect(ep.state, ConvertState.waiting);
      final s2 = p.episodes['ep201']!;
      expect(s2.base.state, ConvertState.converting);
      expect(s2.base.step, ConvertStep.read);
      expect(p.working, {'ep201_male'});
      expect(p.current, 'ep201_male');
      expect(p.finished, isFalse);
    });

    test("the owner's screen says what the tool does", () {
      final s = ownerFirst();
      expect(s.conversion.playable, [1]);
      final all = _info(s, 'all');
      expect(all.value, '2 %');
      expect(
        all.description,
        '1 of 13 episodes made for the male Jesse and 0 of 13 for the female '
        'Jesse. 27 min so far.',
      );
      final left = _info(s, 'left');
      expect(left.value, 'About 2 h');
      expect(left.description, startsWith('An estimate from how fast'));
      final now = _info(s, 'now');
      expect(now.value, 'Season Two, Episode 1');
      expect(
        now.description,
        'Reading your game files for the male Jesse, 23 min so far. This '
        "step also builds the episode's shaders and takes the longest.",
      );
      final ep = _info(s, 'ep101');
      expect(ep.value, 'Male Jesse done, female waiting');
      expect(ep.description, laterText([setupOption('female')]));
      expect(_info(s, 'ep201').value, 'Converting 0 %');
      for (final r in conversionRows(s, _actions).whereType<UiSettingInfo>()) {
        expect('${r.value} ${r.description}', isNot(contains('Checking')));
        expect('${r.value} ${r.description}', isNot(contains('Working')));
      }
    });

    test('the time left before an overlay is made', () {
      final first = converted(
        takeAll(
          linesUntil('first_conversion', 'progress: 1/28 ep101_male slicing'),
        ),
        at: lineTime,
        spent: Duration.zero,
      );
      // One task makes every overlay one after the other and balances both
      // seasons after them, 4 h 24 min.
      expect(_info(first, 'left').value, 'About 4 h');
      expect(_info(first, 'left').description, startsWith('A first estimate'));
    });

    test('a run of several at once shows each overlay in work', () {
      final s = parallel();
      final p = s.conversion;
      final working = [
        for (final e in p.episodes)
          for (final (o, part) in [
            (e.overlay, e.base),
            ('${e.overlay}_female', e.options['female']!),
          ])
            if (part.state == ConvertState.converting) o,
      ];
      expect(working, ['ep101_female', 'ep102', 'ep103']);
      final now = _info(s, 'now');
      expect(now.value, '3 episodes');
      expect(now.description, severalText(3));
      expect(_info(s, 'ep101').value, 'Male Jesse done, female 89 %');
      expect(_info(s, 'ep102').value, startsWith('Converting '));
      expect(_info(s, 'ep201').value, 'Male Jesse done, female waiting');
      expect(_info(s, 'all').description, startsWith('2 of 13 episodes made'));
    });

    test('the end of a run of several at once, with a failed overlay', () {
      final p = takeAll([
        ...toolLines('first_conversion'),
        'ep201_male: made at 5fdaac36',
        ...toolLines('first_conversion_parallel'),
      ]);
      expect(p.episodes['ep101']!.state, ConvertState.done);
      expect(p.episodes['ep102']!.state, ConvertState.done);
      final ep103 = p.episodes['ep103']!;
      expect(ep103.base.isDone, isTrue);
      expect(ep103.options['female']!.state, ConvertState.stopped);
      expect(ep103.state, ConvertState.stopped);
      expect(ep103.message, startsWith('Episode 3 stopped.'));
      // A child's own end is forwarded under its name and ends nothing.
      expect(p.finished, isFalse);
      expect(p.working, isEmpty);
      p.stop('Episode 3 stopped. game: 1 not made');
      expect(
        p.episodes['ep103']!.message,
        'Episode 3 stopped. game: 1 not made',
      );
      expect(p.episodes['ep102']!.state, ConvertState.done);
      // Continue starts a new run: the stopped overlay waits again.
      p.begin();
      expect(
        p.episodes['ep103']!.options['female']!.state,
        ConvertState.waiting,
      );
      expect(p.episodes['ep103']!.base.isDone, isTrue);
    });

    test('a season without female Jesse has one part an episode', () {
      final p = ToolProgress(const ['ep101', 'ep102']);
      for (final l in linesUntil('first_conversion', 'ep101_male: made at')) {
        p.take(l);
      }
      expect(p.episodes['ep101']!.state, ConvertState.done);
      expect(p.episodes['ep101']!.options['female'], isNull);
      p.take('progress: 2/2 ep102_male taking the staged slice');
      expect(p.episodes['ep102']!.base.step, ConvertStep.saved);
      p.take('game: up to date at 5fdaac36');
      expect(p.finished, isTrue);
      expect(
        p.episodes.values.every((e) => e.state == ConvertState.done),
        isTrue,
      );
    });

    test('the lines of a migration in a conversion move no made episode', () {
      final p =
          ToolProgress(const ['ep201', 'ep202'], options: const ['female'])
            ..take('ep201_male: made at 5fdaac36')
            ..take('ep201_female: made at 5fdaac36')
            ..take('ep202_male: made at 5fdaac36')
            ..take('ep202_female: made at 5fdaac36');
      for (final l in toolLines('migration')) {
        if (!l.startsWith('game: ')) p.take(l);
      }
      expect(p.episodes.values.map((e) => e.state), [
        ConvertState.done,
        ConvertState.done,
      ]);
      expect(p.working, isEmpty);
    });
  });

  group('a migration of an older folder', () {
    const overlays = [
      'adv_orderHallTreasureRoom201',
      'ep201',
      'ep201_female',
      'ep202',
      'ep202_female',
      'ep203',
      'ep203_female',
      'ep204',
      'ep204_female',
      'ep205',
      'ep205_female',
      's2',
    ];

    test("the plan's lines before the work finish nothing", () {
      final u = UpdateProgress(overlays);
      for (final l in linesUntil('migration', 's2: format 1 to 2, refresh')) {
        u.take(l);
      }
      expect(u.episodes.values, everyElement(0));
      final small = UpdateProgress(const ['ep101'])
        ..take('ep101: format 0 to 1, mark');
      expect(small.episodes['ep101'], 0);
    });

    test('a run of one overlay after the other', () {
      final u = UpdateProgress(overlays);
      for (final l in linesUntil(
        'migration',
        'progress: 0/12 ep202 slicing materials',
      )) {
        u.take(l);
      }
      expect(u.episodes['ep201'], 1);
      expect(u.episodes['ep202'], closeTo(0.4 / 2, 1e-9));
      expect(u.working.keys, ['ep202']);
      expect(u.begun, 2);
      for (final l in toolLines('migration')) {
        u.take(l);
      }
      expect(u.finished, isTrue);
      expect(u.episodes.values, everyElement(1));
    });

    test('a run of several at once', () {
      final u = UpdateProgress(const [
        'ep202',
        'ep202_female',
        'ep203',
        'ep203_female',
        's2',
      ]);
      for (final l in linesUntil(
        'migration_parallel',
        'progress: 0/12 ep202_female copying',
      )) {
        u.take(l);
      }
      expect(u.working.keys, ['ep202', 'ep203', 'ep202_female']);
      expect(u.episodes['ep202'], closeTo((0.4 + 0.1) / 2, 1e-9));
      expect(u.begun, 2);
      final row = gameFolderRow(
        pending: const ['ep202'],
        update: u,
        running: true,
        onUpdate: () {},
        onShow: () {},
        description: '',
      );
      expect(row.action, 'Updating 2 of 2');
      for (final l in toolLines('migration_parallel')) {
        u.take(l);
      }
      expect(u.episodes['ep202'], 1);
      expect(u.working, isEmpty);
      expect(u.finished, isFalse);
    });
  });

  group("a season's balance", () {
    test('its lines move its part, and the conversion finishes after it', () {
      final p = balanced(['ep101', 'ep102'], const []);
      final c = SetupConversion(
        episodes: [
          for (final e in p.episodes.values)
            if (e.season == 1) e,
        ],
        balances: {1: p.balances[1]!},
      );
      expect(c.finished, isFalse);
      expect(p.take('s1: ready to balance'), isFalse);
      expect(p.take('progress: 9/9 s1 balancing'), isTrue);
      expect(p.balances[1]!.state, ConvertState.converting);
      expect(p.balancing, 1);
      expect(p.current, 's1');
      p.take('progress: 9/9 s1 balancing archives 8/16');
      final a = balanceStepStart['archives']!;
      final b = balanceStepStart['checking']!;
      expect(p.balances[1]!.progress, closeTo(a + (b - a) / 2, 1e-9));
      p.take('progress: 9/9 s1 balancing packing');
      expect(p.balances[1]!.progress, balanceStepStart['packing']);
      p.take('s1: balanced');
      expect(p.balances[1]!.isDone, isTrue);
      expect(p.balances[2]!.state, ConvertState.waiting);
    });

    test('a stop in a balance names the season and leaves the episodes', () {
      final p = balanced(
        ['ep101'],
        ['progress: 9/9 s1 balancing', 'progress: 9/9 s1 balancing reading'],
      )..stop('The balance of Season One stopped.');
      expect(p.balances[1]!.state, ConvertState.stopped);
      expect(p.episodes['ep102']!.state, ConvertState.waiting);
      expect(
        stopMessage(
          StopKind.diskFull,
          's1',
          freeNeeded: 3e9.toInt(),
          disk: '/g',
        ),
        startsWith(
          'The balance of Season One stopped. The disk is full. '
          'Free 3 GB on /g',
        ),
      );
    });

    test('a balance in work shows on its season and in Converting Now', () {
      final s = balancingOne();
      final row =
          conversionRows(s, _actions).firstWhere((r) => r.id == 'b1')
              as UiSettingInfo;
      expect(row.label, 'Season One');
      expect(row.value, startsWith('Balancing '));
      final now = _info(s, 'now');
      expect(now.value, '3 episodes');
      final two = balancingTwo();
      expect(_info(two, 's1').value, 'Ready to play');
      expect(_info(two, 'now').value, 'Season Two');
      expect(_info(holdingOne(), 'b1').value, 'Waits for Play');
      expect(two.conversion.finished, isFalse);
    });
  });

  test('a part begun shows at least 1 % and an unfinished one 99 %', () {
    expect(percentText(0), '0 %');
    expect(percentText(0.004), '1 %');
    expect(percentText(0.996), '99 %');
    expect(percentText(1), '100 %');
  });
}
