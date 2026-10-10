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

    test('a direct write holds until the chore key changes', () async {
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
      await run(rt, 0.5);
      expect(rt.properties('Reuben')['Runtime: Visible'], false);
      await run(rt, 0.5); // 1.5 s: still the chore's true, unchanged
      expect(rt.properties('Reuben')['Runtime: Visible'], false);
      rt.properties('Reuben')['Runtime: Visible'] = true;
      await run(rt, 1); // 2.5 s: the chore key changed to false
      expect(rt.properties('Reuben')['Runtime: Visible'], false);
    });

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

    test('idle slots: replace, kill, loop, priority −500 + slot', () async {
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
        )
        ..chore(
          'b.chore',
          chore(
            'b.chore',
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
      final a = rt.idle.set(1, 'a.chore')!;
      expect((a.priority, a.loop), (-499, true));
      await run(rt, 1); // loops past its 0.5 s length
      expect(a.isPlaying, isTrue);
      final b = rt.idle.set(1, 'b.chore')!;
      await rt.tick(1 / 30);
      expect((a.isPlaying, b.isPlaying), (false, true));
      expect(rt.idle.set(1, null), isNull);
      await rt.tick(1 / 30);
      expect(b.isPlaying, isFalse);
      expect(rt.idle.slot(1), isNull);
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
}
