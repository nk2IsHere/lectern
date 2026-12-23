import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/issue_replay.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:prismarine_debug/prismarine_debug.dart';

void main() {
  group('Issue', () {
    const meta = HistoryMeta(
      frame: 10945,
      time: 182.4,
      wall: 30.5,
      scene: 'adv_theNetherTransition.scene',
    );
    final issue = Issue(
      frames: [
        IssueFrame(
          meta: meta,
          note: 'bow vanishes',
          offset: -0.63,
          marks: [
            Mark(MarkTool.point, [(0.5, 0.5)], label: '1'),
          ],
        ),
      ],
      width: 800,
      height: 450,
      openedAt: 183.03,
    );

    test(
      'README: a full-quality re-render and the state, by exact replay, 3 s ahead',
      () {
        final r = issue
            .readme('/runs/x/dumps/4', commands: issueReplay)
            .join('\n');
        expect(r, contains('Issue: bow vanishes'));
        expect(r, contains('  note: bow vanishes'));
        expect(
          r,
          contains(
            'Frame 10945 at t 182.400 (-0.63 s before the review, 1 mark)',
          ),
        );
        expect(
          r,
          contains(
            '--route=/runs/x/dumps/4/route.jsonl --start-at=t:179.400 '
            '--capture=/runs/x/dumps/4/full --at=182.400',
          ),
        );
        expect(r, contains('--start-at=t:179.400 --dump-at=182.400'));
      },
    );

    test('a report of the free camera names its place', () {
      const place = '1.00000,2.00000,3.00000,0.00000,0.00000,0.00000,1.00000';
      final r = issue
          .readme(
            '/d',
            commands: (dir, f) => issueReplay(dir, f, camera: place),
          )
          .join('\n');
      expect(r, contains('--at=182.400 --free-camera=$place'));
      final a = PlayerArgs.parse([
        '--slice=/d/slices/ep102_male',
        '--capture=/d/full',
        '--at=182.4',
        '--free-camera=$place',
      ]);
      expect(a.freeCamera!.take(7), [1, 2, 3, 0, 0, 0, 1]);
      expect(
        () => PlayerArgs.parse([
          '--slice=/d/slices/ep102_male',
          '--free-camera=1,2,3',
        ]),
        throwsA(isA<UsageError>()),
      );
    });

    test('a frame in the first 3 s replays from 0', () {
      final early = Issue(
        frames: [
          IssueFrame(
            meta: const HistoryMeta(frame: 30, time: 1.5, wall: 1.5),
            offset: 0,
            marks: const [],
          ),
        ],
        width: 800,
        height: 450,
        openedAt: 1.5,
      ).readme('/d', commands: issueReplay);
      expect(
        early.join('\n'),
        contains('--start-at=t:0.000 --capture=/d/full'),
      );
      expect(early.join('\n'), contains('Issue: (no note)'));
    });
  });

  group('args', () {
    test('--history and --review-at', () {
      final d = PlayerArgs.parse(['--slice=/d/slices/ep102_male']);
      expect(d.historySeconds, 3);
      expect(d.reviewAt, isNull);
      final a = PlayerArgs.parse([
        '--slice=/d/slices/ep102_male',
        '--history=5',
        '--review-at=12.5:save',
      ]);
      expect(a.historySeconds, 5);
      expect(a.reviewAt, (at: 12.5, save: true));
      expect(
        PlayerArgs.parse([
          '--slice=/d/slices/ep102_male',
          '--review-at=4',
        ]).reviewAt,
        (at: 4.0, save: false),
      );
      expect(
        () => PlayerArgs.parse([
          '--slice=/d/slices/ep102_male',
          '--review-at=4:x',
        ]),
        throwsA(isA<UsageError>()),
      );
    });
  });
}
