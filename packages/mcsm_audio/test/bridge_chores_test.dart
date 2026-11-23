// The audio bridge's chore resources: sound events, voice lines and
// snapshots played from chore blocks.
import 'dart:io';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

void main() {
  useSliceFixture();

  // The block watcher starts nothing while the chore's bound
  // scene scale is ≤ 0.01; a playing channel is paused, then resumed.
  test(
    'a chore whose scene is paused starts no block and pauses its channels',
    () async {
      manifest(const []);
      fx.chore(
        'c.chore',
        chore(
          'c.chore',
          3,
          [
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 2,
              blocks: [(0.5, 2.5)],
              values: [
                kv('float', 'Time', [sample(0.5, 0), sample(2.5, 2)]),
              ],
            ),
          ],
          [
            ('sfx', [0]),
          ],
        ),
      );
      final (rt, b, r) = setup();
      final scale = _Clock();
      rt.playChore('c.chore').controller.sceneClock = scale;
      await run(rt, b, 1);
      expect(r.of<StartEvent>(), isEmpty);
      scale.timeScale = 1;
      await run(rt, b, 0.6);
      expect(r.of<StartEvent>(), hasLength(1));
      scale.timeScale = 0;
      await run(rt, b, 0.5);
      expect(r.of<SetPaused>().map((p) => p.paused), [true]);
      scale.timeScale = 1;
      await run(rt, b, 0.1);
      expect(r.of<SetPaused>().map((p) => p.paused), [true, false]);
    },
  );

  test('a SoundEventData block starts its event once on block entry (offset '
      'by the resource time under the 0.5 s tolerance); contribution is its '
      'volume; curves become parameters by Symbol; the chore end sends a '
      'Telltale stop', () async {
    manifest(const []);
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        3,
        [
          resource(
            resName: 'aaaa000000000001',
            typeCrc: TypeCrc.soundEvent,
            resLength: 1,
            blocks: [(1.0, 2.0)],
            values: [
              kv('float', 'Time', [sample(1, 0), sample(2, 1)]),
              kv('float', 'contribution', [sample(1, 0.5)]),
              audioCurve('pAN', [sample(0, 0.25)]),
              audioCurve('Unknown Curve', [sample(0, 3)]),
              audioCurve('Stop Trigger', [sample(0, 1)]),
            ],
            props: [
              {
                'type': 'Set<Symbol>',
                'key': {
                  r'$sym': symbolOf('Audio Logic Properties'),
                  'name': 'Audio Logic Properties',
                },
                'value': [
                  {
                    r'$sym': symbolOf('logic_genderSFX'),
                    'name': 'logic_genderSFX',
                  },
                ],
              },
            ],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    // PlayerChoice.lua OnLogicReady: male Jesse (Player Choice 4) → 1.
    rt.properties('logic_game')['logic_genderSFX'] = 1.0;
    rt.playChore('c.chore');
    await run(rt, b, 4);
    final starts = r.log.where((e) => e.$2 is StartEvent).toList();
    expect(starts, hasLength(1));
    final (at, s as StartEvent) = starts.single;
    expect(s.path, 'event:/hit');
    expect(at, closeTo(1.0, 2 / 60 + 1e-9));
    expect((s.late, s.seek < 0.05), (0.5, true));
    expect(r.of<SetVolume>().first.volume, closeTo(0.5, 1e-9));
    final params = {for (final p in r.of<SetParameter>()) p.name: p.value};
    expect(params, {'Pan': 0.25, 'logic_genderSFX': 1.0});
    expect(r.of<StopEvent>(), hasLength(1));
    expect(r.of<StopEvent>().single.fade, isTrue);
    expect(r.of<StopEvent>().where((s) => !isChannelStop(s)), isEmpty);
  });

  test('with Minecraft2.exe\'s rules the chore\'s end stops its channel '
      'immediately (formats/s2/sound-frame.md "Stops and start '
      'positions")', () async {
    manifest(const []);
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        3,
        [
          resource(
            resName: 'aaaa000000000001',
            typeCrc: TypeCrc.soundEvent,
            resLength: 1,
            blocks: [(1.0, 2.0)],
            values: [
              kv('float', 'Time', [sample(1, 0), sample(2, 1)]),
            ],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.engine.rules = EngineRules.minecraft2;
    rt.playChore('c.chore');
    await run(rt, b, 4);
    expect(r.of<StartEvent>(), hasLength(1));
    expect(r.of<StopEvent>().single.fade, isFalse);
  });

  test('a voice line plays the speaker\'s Dialog Event with its file; '
      'contribution × LangRes Volume is its volume', () async {
    manifest(const []);
    fx.chore(
      'v.chore',
      chore(
        'v.chore',
        2,
        [
          resource(
            resName: 'bbbb000000000007',
            typeCrc: TypeCrc.languageRes,
            resLength: 1,
            blocks: [(0.5, 1.5)],
            values: [
              kv('float', 'contribution', [sample(0.5, 1)]),
              kv('float', 'LangRes Volume', [
                sample(0.5, 1.4),
              ], flags: 0x21000000),
              audioCurve('Langs EQ High', [sample(0, 0.8)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('v.chore');
    await run(rt, b, 1);
    final s = r.of<StartEvent>().single;
    expect((s.path, s.sound), ('event:/Langs/Character 2D', '7.mp3'));
    expect(r.of<SetVolume>().first.volume, closeTo(1.4, 1e-9));
    final p = r.of<SetParameter>().single;
    expect(p.name, 'Langs EQ High');
    expect(p.value, closeTo(0.8, 1e-6));
  });

  test('with Minecraft2.exe\'s rules a line with no recording starts no '
      'voice event (formats/telltale/sound-runtime.md "Voice")', () async {
    manifest(const []);
    fx.chore(
      'v.chore',
      chore(
        'v.chore',
        2,
        [
          resource(
            resName: 'bbbb000000000007',
            typeCrc: TypeCrc.languageRes,
            resLength: 1,
            blocks: [(0.5, 1.5)],
            values: [
              kv('float', 'contribution', [sample(0.5, 1)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    Future<int> starts() async {
      final (rt, b, r) = setup();
      rt.engine.rules = EngineRules.minecraft2;
      rt.playChore('v.chore');
      await run(rt, b, 1.2);
      return r.of<StartEvent>().length;
    }

    expect(await starts(), 0);
    Directory('${fx.dir.path}/audio/voice').createSync(recursive: true);
    File('${fx.dir.path}/audio/voice/7.ogg').writeAsBytesSync(const [0]);
    expect(await starts(), 1);
  });

  test('a nested chore\'s voice waits for its resource in the parent: '
      'played after the frame\'s chore update, it starts with its block, not '
      'with the parent (EXE: Ep104 fightOutro_1 → fightOutro_4)', () async {
    manifest(const []);
    final inner = chore(
      'inner.chore',
      1.5,
      [
        resource(
          resName: 'bbbb000000000007',
          typeCrc: TypeCrc.languageRes,
          resLength: 1.5,
          blocks: [(0, 1.5)],
          values: [
            kv('float', 'contribution', [sample(0, 0), sample(0, 1)]),
          ],
        ),
      ],
      [
        ('Jesse', [0]),
      ],
    );
    fx.chore(
      'outer.chore',
      chore(
        'outer.chore',
        4,
        [
          resource(
            resName: '2222222222222222',
            typeCrc: TypeCrc.chore,
            resLength: 1.5,
            embedded: true,
            embeddedChore: inner,
            values: [
              kv('float', 'Time', [sample(2, 0), sample(3.5, 1)]),
              kv('float', 'contribution', [
                sample(2, 0),
                sample(2, 1),
                sample(3.5, 1),
                sample(3.5, 0),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    await run(rt, b, 0.5);
    // Played between the frame's chore update and the sound update (a
    // dialog's chore at step 10).
    rt.playChore('outer.chore');
    b.update();
    expect(r.of<StartEvent>(), isEmpty);
    await run(rt, b, 1.9);
    expect(r.of<StartEvent>(), isEmpty);
    await run(rt, b, 0.2);
    expect(r.of<StartEvent>().single.sound, '7.mp3');
  });

  test('a chore sound\'s volume takes its controller\'s sound volume '
      '(ControllerSetSoundVolume): GameDialog\'s '
      'cross-fade clone at 0 is silent', () async {
    manifest(const []);
    for (final f in ['m.chore', 'h.chore']) {
      fx.chore(
        f,
        chore(
          f,
          2,
          [
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 1,
              blocks: [(0.5, 1.5)],
              values: const [],
            ),
          ],
          [
            ('sfx', [0]),
          ],
        ),
      );
    }
    final (rt, b, r) = setup();
    // Dialog_TransitionToTime (GameDialog.lua): ChorePlay the dialog's chore,
    // then ControllerSetSoundVolume(clone, 0).
    rt.playChore('m.chore').controller.ownSoundVolume = 0;
    rt.playChore('h.chore').controller.ownSoundVolume = 0.5;
    await run(rt, b, 1);
    final starts = r.of<StartEvent>().toList();
    expect(starts, hasLength(2));
    final vol = {for (final v in r.of<SetVolume>()) v.id: v.volume};
    expect(vol[starts[0].id], 0);
    expect(vol[starts[1].id], closeTo(0.5, 1e-9));
  });

  test('a SoundEventSnapshotData resource: Intensity = 100 × contribution, '
      'stopped past its block end', () async {
    manifest(const []);
    fx.chore(
      's.chore',
      chore(
        's.chore',
        3,
        [
          resource(
            resName: 'aaaa000000000002',
            typeCrc: TypeCrc.soundSnapshot,
            resLength: 1,
            blocks: [(0.5, 1.5)],
            values: [
              kv('float', 'contribution', [sample(0, 0.3)]),
            ],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('s.chore');
    await run(rt, b, 1);
    expect(r.of<StartSnapshot>().single.path, 'snapshot:/Verb');
    expect(r.of<SetSnapshotParameter>().first.value, closeTo(30, 1e-6));
    expect(r.of<StopSnapshot>(), isEmpty);
    await run(rt, b, 1);
    expect(r.of<StopSnapshot>(), hasLength(1));
  });

  test('an unresolved event is a problem named once, never an error', () async {
    manifest(const []);
    fx.chore(
      'u.chore',
      chore(
        'u.chore',
        3,
        [
          resource(
            resName: 'ffff000000000009',
            typeCrc: TypeCrc.soundEvent,
            resLength: 0.5,
            blocks: [(0.2, 0.7), (1.0, 1.5)],
          ),
        ],
        [
          ('sfx', [0]),
        ],
      ),
    );
    final (rt, b, r) = setup();
    rt.playChore('u.chore');
    await run(rt, b, 2);
    expect(r.log, isEmpty);
    expect(
      b.problems.where((p) => p.contains('ffff000000000009')),
      hasLength(1),
    );
  });
}

/// A scene clock a test moves.
final class _Clock extends SceneClock {
  _Clock() {
    timeScale = 0;
  }
}
