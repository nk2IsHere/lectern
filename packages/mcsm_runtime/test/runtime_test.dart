import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  Runtime runtime() => Runtime(SliceIndex(fx.path));
  Future<void> run(Runtime rt, double seconds) async {
    for (var i = 0; i < (seconds * 30).round(); i++) {
      await rt.tick(1 / 30);
    }
  }

  group('scheduler', () {
    test(
      'wait resolves on the tick that crosses its time, not before',
      () async {
        final rt = runtime();
        double? at;
        rt.scheduler.start(() async {
          await rt.scheduler.wait(0.5);
          at = rt.time;
        });
        await run(rt, 0.45);
        expect(at, isNull);
        await run(rt, 0.1);
        expect(at, closeTo(0.5, 1 / 30 + 1e-9));
        expect(at! >= 0.5 - 1e-9, isTrue);
      },
    );

    test('a killed task never resumes', () async {
      final rt = runtime();
      var resumed = false;
      final task = rt.scheduler.start(() async {
        await rt.scheduler.wait(0.2);
        resumed = true;
      });
      await run(rt, 0.1);
      task.kill();
      await run(rt, 0.5);
      expect(resumed, isFalse);
      expect(task.isDone, isTrue);
    });

    test('nextFrame resumes on the next tick', () async {
      final rt = runtime();
      final seen = <double>[];
      rt.scheduler.start(() async {
        seen.add(rt.time);
        await rt.scheduler.nextFrame();
        seen.add(rt.time);
      });
      await run(rt, 3 / 30);
      expect(seen.length, 2);
      expect(seen[1] - seen[0], closeTo(1 / 30, 1e-9));
    });
  });

  Map<String, Object?> visTrack(List<Map<String, Object?>> samples) => resource(
    resName: '3333333333333333',
    agentResource: true,
    flags: 0x8,
    priority: 100000,
    values: [kv('bool', 'Runtime: Visible', samples)],
  );

  group('properties', () {
    test('a chore write persists after the chore stops', () async {
      fx.chore(
        'hide.chore',
        chore(
          'hide.chore',
          1,
          [
            visTrack([sample(0, true, 1), sample(0.5, false, 1)]),
          ],
          [
            ('Reuben', [0]),
          ],
        ),
      );
      final rt = runtime();
      final events = <(String, Object?)>[];
      rt.properties('Reuben').changes.listen(events.add);
      final h = rt.playChore('hide.chore');
      await run(rt, 2);
      expect(h.isPlaying, isFalse);
      expect(rt.properties('reuben')['Runtime: Visible'], false);
      expect(events.last, ('Runtime: Visible', false));
      expect(
        rt.log.lines.where((l) => l['type'] == 'visible').last,
        containsPair('value', false),
      );
      expect(rt.propertyAgents, contains('Reuben'));
    });

    test(
      'a transient (0x100000) value goes when its chore ends: the runtime value shows again',
      () async {
        fx.chore(
          'hide.chore',
          chore(
            'hide.chore',
            1,
            [
              resource(
                resName: '3333333333333333',
                agentResource: true,
                flags: 0x8,
                values: [
                  kv('bool', 'Runtime: Visible', [
                    sample(0, false, 1),
                  ], flags: 0x05100000),
                ],
              ),
            ],
            [
              ('Reuben', [0]),
            ],
          ),
        );
        final rt = runtime();
        rt.properties('Reuben')['Runtime: Visible'] = true;
        final events = <(String, Object?)>[];
        rt.properties('Reuben').changes.listen(events.add);
        final h = rt.playChore('hide.chore');
        await run(rt, 0.5);
        expect(rt.properties('Reuben')['Runtime: Visible'], false);
        // The runtime set R still holds true under the transient E.
        expect(
          rt.agentRuntimeSet('Reuben').get(keyOf('Runtime: Visible'))?.value,
          true,
        );
        await run(rt, 1);
        expect(h.isPlaying, isFalse);
        expect(rt.properties('Reuben')['Runtime: Visible'], true);
        expect(events, [
          ('Runtime: Visible', false),
          ('Runtime: Visible', true),
        ]);
      },
    );

    // Ep105 chickenCrossing_10's empty "Scene: Location Info" on the crown:
    // AddAnimation registers every transient value, keys or not, and while
    // it gives nothing E holds R's live value; the key leaves E (firing the
    // callbacks) only with the chore.
    test('a transient value with no keys holds an E key mirroring R until its '
        'chore ends (0x95fae0, 0x95ed30)', () async {
      fx.chore(
        'empty.chore',
        chore(
          'empty.chore',
          1,
          [
            resource(
              resName: '3333333333333333',
              agentResource: true,
              flags: 0x8,
              values: [
                kv('bool', 'Runtime: Visible', [], flags: 0x05100000),
              ],
            ),
          ],
          [
            ('Reuben', [0]),
          ],
        ),
      );
      final rt = runtime();
      rt.properties('Reuben')['Runtime: Visible'] = true;
      final e = rt.agentTransientSet('Reuben');
      final key = keyOf('Runtime: Visible');
      final h = rt.playChore('empty.chore');
      await run(rt, 0.3);
      expect(e.own(key)?.value, true);
      rt.properties('Reuben')['Runtime: Visible'] = false;
      await run(rt, 0.1);
      expect(e.own(key)?.value, false);
      expect(rt.properties('Reuben')['Runtime: Visible'], false);
      await run(rt, 1);
      expect(h.isPlaying, isFalse);
      expect(e.own(key), isNull);
    });

    // use_chestA_1's flint and steel (REPORT-montage-bugs bug 3): the clip's
    // persistent hide equals the transient one, and still reaches R.
    test('a persistent value under an equal transient one still lands in R '
        '(0x95ed30 compares against the destination)', () async {
      fx.chore(
        'flint.chore',
        chore(
          'flint.chore',
          1,
          [
            resource(
              resName: '3333333333333333',
              agentResource: true,
              flags: 0x8,
              values: [
                kv('bool', 'Runtime: Visible', [
                  sample(0, false, 1),
                ], flags: 0x05100000),
              ],
            ),
            resource(
              resName: '4444444444444444',
              agentResource: true,
              flags: 0x8,
              values: [
                kv('bool', 'Runtime: Visible', [
                  sample(0, true, 1),
                  sample(0.5, false, 1),
                ], flags: 0x05080000),
              ],
            ),
          ],
          [
            ('Reuben', [0, 1]),
          ],
        ),
      );
      final rt = runtime();
      rt.properties('Reuben')['Runtime: Visible'] = false;
      final h = rt.playChore('flint.chore');
      await run(rt, 0.75);
      expect(
        rt.agentRuntimeSet('Reuben').get(keyOf('Runtime: Visible'))?.value,
        false,
      );
      await run(rt, 1);
      expect(h.isPlaying, isFalse);
      expect(rt.properties('Reuben')['Runtime: Visible'], false);
    });

    test(
      'a direct write under a transient value is hidden until the chore ends, then shows',
      () async {
        fx.chore(
          'hide.chore',
          chore(
            'hide.chore',
            1,
            [
              resource(
                resName: '3333333333333333',
                agentResource: true,
                flags: 0x8,
                values: [
                  kv('bool', 'Runtime: Visible', [
                    sample(0, true, 1),
                  ], flags: 0x05100000),
                ],
              ),
            ],
            [
              ('Reuben', [0]),
            ],
          ),
        );
        final rt = runtime();
        rt.properties('Reuben')['Runtime: Visible'] = true;
        rt.playChore('hide.chore');
        await run(rt, 0.3);
        rt.properties('Reuben')['Runtime: Visible'] = false;
        expect(rt.properties('Reuben')['Runtime: Visible'], true);
        await run(rt, 1.5);
        expect(rt.properties('Reuben')['Runtime: Visible'], false);
      },
    );

    test(
      'a direct write is overwritten while a chore still animates the key (AnimationManager 0x95ed30)',
      () async {
        fx.chore(
          'vis.chore',
          chore(
            'vis.chore',
            4,
            [
              visTrack([sample(0, true, 1), sample(2, false, 1)]),
            ],
            [
              ('Reuben', [0]),
            ],
          ),
        );
        final rt = runtime()..playChore('vis.chore');
        await run(rt, 0.5);
        rt.properties('Reuben')['Runtime: Visible'] = false;
        expect(rt.properties('Reuben')['Runtime: Visible'], false);
        await rt.tick(1 / 30); // the chore's mixed true differs: re-applied
        expect(rt.properties('Reuben')['Runtime: Visible'], true);
        await run(rt, 2); // 2.5 s: the chore key changed to false
        expect(rt.properties('Reuben')['Runtime: Visible'], false);
      },
    );

    test('unset keys fall back to the manifest', () {
      fx.json('manifest.json', {
        'agents': [
          {
            'name': 'adv_x.scene',
            'kind': 'scene',
            'skeleton': null,
            'keys': {'Fog Enabled': true},
          },
        ],
      });
      final rt = runtime();
      expect(rt.scene.sceneAgent, 'adv_x.scene');
      expect(rt.properties('adv_x.scene')['Fog Enabled'], true);
    });
  });

  group('chore handles and idle slots', () {
    test(
      'done completes the frame after the end; kill completes at once',
      () async {
        fx
          ..clip('a', x: 1)
          ..chore(
            'a.chore',
            chore(
              'a.chore',
              0.5,
              [
                resource(
                  file: 'a.anm',
                  typeCrc: TypeCrc.animation,
                  resLength: 0.5,
                ),
              ],
              [
                ('Jesse', [0]),
              ],
            ),
          );
        final rt = runtime();
        final h = rt.playChore('a.chore');
        double? doneAt;
        h.done.then((_) => doneAt = rt.time);
        await run(rt, 0.5);
        expect(doneAt, isNull);
        await run(rt, 0.1);
        expect(doneAt, isNotNull);
        final k = rt.playChore('a.chore');
        var killed = false;
        k.done.then((_) => killed = true);
        k.kill();
        await Future<void>.delayed(Duration.zero);
        expect(killed, isTrue);
        expect(
          rt.log.lines.map((l) => l['type']),
          containsAllInOrder(['chore_start', 'chore_end']),
        );
      },
    );

    test('a task killed while awaiting a chore never resumes', () async {
      fx
        ..clip('a', x: 1)
        ..chore(
          'a.chore',
          chore(
            'a.chore',
            0.5,
            [
              resource(
                file: 'a.anm',
                typeCrc: TypeCrc.animation,
                resLength: 0.5,
              ),
            ],
            [
              ('Jesse', [0]),
            ],
          ),
        );
      final rt = runtime();
      var resumed = false;
      final task = rt.scheduler.start(() async {
        await rt.playChore('a.chore').done;
        resumed = true;
      });
      await run(rt, 0.1);
      task.kill();
      await run(rt, 1);
      expect(resumed, isFalse);
      expect(task.isDone, isTrue);
    });

    test('done completes when an end-paused chore reaches its end (the end '
        'callback), while the chore keeps holding', () async {
      fx
        ..clip('a', x: 1)
        ..chore(
          'a.chore',
          chore(
            'a.chore',
            0.5,
            [
              resource(
                file: 'a.anm',
                typeCrc: TypeCrc.animation,
                resLength: 0.5,
              ),
            ],
            [
              ('Jesse', [0]),
            ],
            flags: 4 | 8,
          ),
        );
      final rt = runtime();
      final h = rt.playChore('a.chore');
      double? doneAt;
      h.done.then((_) => doneAt = rt.time);
      await run(rt, 0.7);
      expect(doneAt, isNotNull);
      expect(h.isPlaying, isTrue);
    });

    group('idle slots (IdleManager, REPORT-executor Q6)', () {
      void two() {
        for (final n in const ['a', 'b']) {
          fx.chore(
            '$n.chore',
            chore(
              '$n.chore',
              0.5,
              [
                resource(
                  file: 'a.anm',
                  typeCrc: TypeCrc.animation,
                  resLength: 0.5,
                ),
              ],
              [
                ('Jesse', [0]),
              ],
            ),
          );
        }
        fx.clip('a', x: 1);
      }

      List<Object?> starts(Runtime rt) => [
        for (final l in rt.log.lines)
          if (l['type'] == 'chore_start') (l['file'], l['priority']),
      ];

      test('Project.lua prefs: immediate, Background base -500', () async {
        two();
        final rt = runtime();
        rt.idle.defaults.addAll(IdleManager.projectDefaults());
        final a = rt.idle.set('DlgContext1', 1, 'a.chore')!;
        expect((a.priority, a.loop), (-500, true));
        await run(rt, 1); // loops past its 0.5 s length
        expect(a.isPlaying, isTrue);
        final b = rt.idle.set('DlgContext1', 1, 'b.chore')!;
        // Played at counter++ (base + 1), then activated to the base.
        expect(starts(rt), [('a.chore', -500), ('b.chore', -499)]);
        expect((a.isPlaying, b.isPlaying, b.priority), (false, true, -500));
        expect(rt.idle.current('DlgContext1', 1), same(b));
        expect(rt.idle.set('DlgContext1', 1, null), isNull);
        expect(b.isPlaying, isFalse);
        expect(rt.idle.current('DlgContext1', 1), isNull);
      });

      test(
        'engine defaults: ease 0.25 from contribution 0, base -998',
        () async {
          two();
          final rt = runtime();
          final a = rt.idle.set('DlgContext1', 2, 'a.chore')!;
          expect(a.priority, -998);
          expect(a.controller.ownContribution, 0);
          await run(rt, 0.1);
          expect(a.controller.ownContribution, inExclusiveRange(0, 1));
          await run(rt, 0.3);
          expect(a.controller.ownContribution, 1);
          expect(rt.idle.current('DlgContext1', 2), same(a));
          final b = rt.idle.set('DlgContext1', 2, 'b.chore')!;
          expect(b.priority, -997);
          await run(rt, 0.1);
          expect((a.isPlaying, b.isPlaying), (true, true));
          await run(rt, 0.3);
          expect((a.isPlaying, b.isPlaying, b.priority), (false, true, -998));
        },
      );

      test(
        'clearGroup clears that group only, at once with immediate prefs',
        () async {
          two();
          final rt = runtime();
          rt.idle.defaults.addAll(IdleManager.projectDefaults());
          final a = rt.idle.set('DlgContext1', 1, 'a.chore')!;
          final b = rt.idle.set('DlgContext1', 3, 'b.chore')!;
          final c = rt.idle.set('DlgContext2', 1, 'a.chore')!;
          rt.idle.clearGroup('DlgContext1');
          expect((a.isPlaying, b.isPlaying, c.isPlaying), (false, false, true));
          expect(b.priority, -998);
        },
      );

      test('a slot without defaults has base priority 100', () {
        two();
        final rt = runtime();
        expect(rt.idle.set('g', 12, 'a.chore')!.priority, 100);
      });
    });
  });

  group('event log', () {
    test(
      'lines start and end with their landb text, markup stripped',
      () async {
        fx
          ..clip('7', x: 0)
          ..chore(
            'l.chore',
            chore(
              'l.chore',
              3,
              [
                resource(
                  resName: 'bbbb000000000007',
                  typeCrc: TypeCrc.languageRes,
                  resLength: 1,
                  values: [
                    kv('float', 'contribution', [
                      sample(0.5, 0.0),
                      sample(0.5, 1.0),
                      sample(1.5, 1.0),
                      sample(1.5, 0.0),
                    ]),
                  ],
                ),
              ],
              [
                ('Jesse', [0]),
              ],
            ),
          );
        final rt = runtime()..playChore('l.chore');
        await run(rt, 2);
        final lines = rt.log.lines
            .where((l) => '${l['type']}'.startsWith('line_'))
            .toList();
        expect([for (final l in lines) l['type']], ['line_start', 'line_end']);
        expect(lines.first, containsPair('id', 7));
        expect(lines.first, containsPair('agent', 'Jesse'));
        expect(lines.first, containsPair('text', 'Hi.'));
        // Runtime time: the play frame shows chore t = 0 (one frame), and the
        // 1/30 steps reach the 0.5 key from just below it (one more).
        expect(lines.first['t'] as double, closeTo(0.5, 2 / 30 + 1e-9));
      },
    );

    test('stripMarkup removes [..] and {..} directions', () {
      expect(
        stripMarkup(
          '[pickup3][thoughtfully]{ConfusedA}{Intensity-Medium}Would you {SternA}rather',
        ),
        'Would you rather',
      );
    });

    test('the log writes JSON lines', () {
      final log = EventLog()..add(1.5, 'camera', {'name': 'cam_A'});
      expect(log.toJsonLines(), '{"t":1.5,"type":"camera","name":"cam_A"}\n');
    });
  });

  // Episode M0 (R2): runtime properties are per (agent, scene), as the exe's
  // "<agent>:<scene>" Runtime Properties; they persist across scene changes.
  test('properties follow the live scene\'s agent and persist per scene', () {
    fx.json('manifest.json', {
      'scene': 's1.scene',
      'agents': [
        {
          'name': 'A',
          'kind': 'mesh',
          'skeleton': null,
          'scene': 's1.scene',
          'keys': {'k': 1.0},
        },
        {
          'name': 'A',
          'kind': 'mesh',
          'skeleton': null,
          'scene': 's2.scene',
          'keys': {'k': 2.0},
        },
      ],
    });
    final rt = runtime();
    final s1 = rt.slice.agent('A', scene: 's1.scene')!;
    final s2 = rt.slice.agent('A', scene: 's2.scene')!;
    var live = s1;
    rt.slice.liveAgent = (n) => n == 'a' ? live : null;
    expect(rt.properties('A')['k'], 1.0);
    rt.properties('A')['k'] = 5.0;
    live = s2;
    expect(rt.properties('A')['k'], 2.0);
    live = s1;
    expect(rt.properties('A')['k'], 5.0);
  });

  // A chore plays a clip the slice lacks for the agent's skeleton (the
  // zombie hit react before the prop-callback rule): the game's run log
  // warns, once.
  test('a missing clip reaches the event log as a warning, once', () async {
    fx.chore(
      'hit.chore',
      chore(
        'hit.chore',
        1,
        [
          resource(
            file: 'gone.anm',
            typeCrc: TypeCrc.animation,
            resLength: 1,
            values: [
              kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final rt = runtime();
    rt.playChore('hit.chore');
    await run(rt, 0.2);
    rt.playChore('hit.chore');
    await run(rt, 0.2);
    expect(rt.engine.problems, contains('no clip gone.anm for skM1_jesse'));
    expect(
      [
        for (final l in rt.log.lines)
          if (l['type'] == 'warning') l['what'],
      ],
      ['no clip gone.anm for skM1_jesse'],
    );
  });
}
