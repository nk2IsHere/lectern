// The audio bridge's pause rules: scene time scales, the bottom scene,
// drifting scenes and music orphans.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

void main() {
  useSliceFixture();

  group('pause', () {
    Map<String, Object?> music(String name, String sym) => {
      'name': name,
      'kind': 'other',
      'skeleton': null,
      'keys': {
        'Sound Music - Event Name': eventName(sym),
        'Sound Music - Play': true,
      },
      'props': ['module_sound_music_interface.prop'],
    };

    (Runtime, AudioBridge, Recorder, FakeScenes, Map<String, bool>)
    pauseSetup() {
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      final sc = FakeScenes();
      final live = <String, bool>{};
      final b = AudioBridge(
        rt,
        banks(),
        r,
        symbols: symbols,
        scenes: sc,
        agentLive: (a) => live[a] ?? true,
      );
      return (rt, b, r, sc, live);
    }

    List<(int, bool)> paused(Recorder r) => [
      for (final p in r.of<SetPaused>()) (p.id, p.paused),
    ];

    test('the bottom scene\'s music pauses at time scale 0 and resumes in '
        'place (no stop, no restart)', () async {
      manifest([music('audio_music_interface_x', 'dddd000000000002')]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      final id = r.of<StartEvent>().single.id;
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 0.2);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.2);
      expect(paused(r), [(id, true), (id, false)]);
      expect(r.of<StartEvent>(), hasLength(1));
      expect(r.of<StopChannel>(), isEmpty);
    });

    test('music of a scene that is not the bottom scene pauses; the bottom '
        'scene\'s plays', () async {
      manifest([
        music('audio_music_interface_x', 'dddd000000000002'),
        music('audio_music_interface_menu', 'dddd000000000003'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..of['audio_music_interface_menu'] = 'ui_bg.scene'
        ..bottom = 'adv_x.scene';
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      final x = r.of<StartEvent>().single.id;
      // The menu: the treehouse paused and hidden, the music scene bottom.
      sc
        ..scale['adv_x.scene'] = 0
        ..bottom = 'ui_bg.scene';
      live['audio_music_interface_menu'] = true;
      await run(rt, b, 0.2);
      final menu = r.of<StartEvent>().last.id;
      expect(r.of<StartEvent>().last.path, 'event:/music/b');
      expect(paused(r), [(x, true)]);
      // Closed: the menu music's scene goes; the treehouse resumes.
      sc
        ..scale['adv_x.scene'] = 1
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      expect(paused(r), unorderedEquals([(x, true), (menu, true), (x, false)]));
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      // Don't Drift false: an orphan, not stopped.
      expect(r.of<StopChannel>(), isEmpty);
      // Reopened: the same event adopts the orphan and resumes it.
      sc
        ..scale['adv_x.scene'] = 0
        ..bottom = 'ui_bg.scene';
      live['audio_music_interface_menu'] = true;
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>(), hasLength(2));
      expect(paused(r).last, (menu, false));
    });

    test('S2: music in the hidden audio.scene plays though it is not the '
        'bottom scene, and still pauses at time scale 0', () async {
      manifest([music('audioScene_musicInterfaceaudio', 'dddd000000000002')]);
      final (rt, b, r, sc, _) = pauseSetup();
      rt.engine.rules = EngineRules.minecraft2;
      sc
        ..of['audioScene_musicInterfaceaudio'] = 'audio.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      final id = r.of<StartEvent>().single.id;
      expect(paused(r), isEmpty);
      sc.scale['audio.scene'] = 0;
      await run(rt, b, 0.2);
      expect(paused(r), [(id, true)]);
    });

    // Episode M0 (Task 3): an episode slice's scenes share agent names; a
    // module is its scene's entry, live while that scene is open.
    test('same-named music of two scenes: the next scene adopts the same '
        'event, and a different event stops the orphan', () async {
      Map<String, Object?> tagged(String scene, String sym) => {
        ...music('music', sym),
        'scene': scene,
      };
      manifest([
        tagged('a.scene', 'dddd000000000002'),
        tagged('b.scene', 'dddd000000000002'),
        tagged('c.scene', 'dddd000000000003'),
      ]);
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      var open = 'a.scene';
      final b = AudioBridge(
        rt,
        banks(),
        r,
        symbols: symbols,
        entryLive: (e) => e.scene == open,
      );
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>().single.path, 'event:/music/a');
      open = 'b.scene';
      await run(rt, b, 0.2);
      // Adopted: no new channel, nothing stopped.
      expect(r.of<StartEvent>(), hasLength(1));
      expect(r.of<StopChannel>(), isEmpty);
      open = 'c.scene';
      await run(rt, b, 0.2);
      expect(r.of<StartEvent>().last.path, 'event:/music/b');
      expect(r.of<StopChannel>(), hasLength(1));
    });

    // A drifting scene's track keeps playing when its scene isn't the
    // bottom one.
    test('a drifting scene\'s music keeps playing off the bottom', () async {
      manifest([music('audio_music_interface_x', 'dddd000000000002')]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_music_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.2);
      sc
        ..drift.add('adv_x.scene')
        ..bottom = 'adv_y.scene';
      await run(rt, b, 0.2);
      expect(paused(r), isEmpty);
    });

    test('a new music channel stops the orphans', () async {
      manifest([
        music('audio_music_interface_menu', 'dddd000000000003'),
        music('audio_music_interface_y', 'dddd000000000002'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      live['audio_music_interface_y'] = false;
      await run(rt, b, 0.2);
      final menu = r.of<StartEvent>().single.id;
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      expect(r.of<StopChannel>(), isEmpty);
      live['audio_music_interface_y'] = true;
      await run(rt, b, 0.2);
      expect(r.of<StopChannel>().single.id, menu);
    });

    // An orphan left with a Fade Time fades over it (its own, read when it was
    // left), then stops.
    test('a new music channel fades an orphan over its own Fade Time, then '
        'stops it', () async {
      manifest([
        {
          ...music('audio_music_interface_menu', 'dddd000000000003'),
          'keys': {
            'Sound Music - Event Name': eventName('dddd000000000003'),
            'Sound Music - Play': true,
            'Sound Music - Fade Time': 1.0,
          },
        },
        music('audio_music_interface_y', 'dddd000000000002'),
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      live['audio_music_interface_y'] = false;
      // Past its own one-second fade-in.
      await run(rt, b, 1.2);
      final menu = r.of<StartEvent>().single.id;
      live['audio_music_interface_menu'] = false;
      await run(rt, b, 0.2);
      live['audio_music_interface_y'] = true;
      await run(rt, b, 0.5);
      // Half way through the one-second fade: about half the volume.
      expect(r.of<StopChannel>(), isEmpty);
      final v = r.log
          .where((e) => e.$2 is SetVolume && (e.$2 as SetVolume).id == menu)
          .last;
      expect((v.$2 as SetVolume).volume, closeTo(0.5, 0.05));
      await run(rt, b, 0.6);
      expect(r.of<StopChannel>().single.id, menu);
    });

    // A new channel's controller fades in over the track's Fade Time
    // (FadeIn), else plays at once.
    test('a new music channel fades in over its Fade Time', () async {
      manifest([
        {
          ...music('audio_music_interface_y', 'dddd000000000002'),
          'keys': {
            'Sound Music - Event Name': eventName('dddd000000000002'),
            'Sound Music - Play': true,
            'Sound Music - Volume': 0.5,
            'Sound Music - Fade Time': 1.0,
          },
        },
      ]);
      final (rt, b, r, sc, live) = pauseSetup();
      await run(rt, b, 0.5);
      final id = r.of<StartEvent>().single.id;
      double last() =>
          (r.log
                      .where(
                        (e) =>
                            e.$2 is SetVolume && (e.$2 as SetVolume).id == id,
                      )
                      .last
                      .$2
                  as SetVolume)
              .volume;
      final first =
          r.log
                  .firstWhere(
                    (e) => e.$2 is SetVolume && (e.$2 as SetVolume).id == id,
                  )
                  .$2
              as SetVolume;
      expect(first.volume, 0);
      // Half way: about half of the track's 0.5.
      expect(last(), closeTo(0.25, 0.03));
      await run(rt, b, 0.7);
      expect(last(), 0.5);
    });

    test('ambience pauses with its scene; its timers freeze', () async {
      fx.json('json/ambience/x.ambience.json', {
        'root': {
          'mEvents': [
            {
              'mEventname': eventName('dddd000000000001'),
              'mPlayChance': 100.0,
              'mSilentTimeRange': {'min': 0.3, 'max': 0.3},
              'mPlayTimeRange': {'min': 0.3, 'max': 0.3},
              'mVolumeRangedB': {'min': 0.0, 'max': 0.0},
              'mVolumeFadeTimeRange': {'min': 0.0, 'max': 0.0},
            },
          ],
        },
      });
      manifest([
        {
          'name': 'audio_ambience_interface_x',
          'kind': 'other',
          'skeleton': null,
          'keys': {
            'Sound Ambience - Play': true,
            'Sound Ambience - Definition': {
              r'$handle': '1',
              'file': 'x.ambience',
            },
          },
          'props': ['module_sound_ambience_interface.prop'],
        },
      ]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_ambience_interface_x'] = 'adv_x.scene'
        ..bottom = 'adv_x.scene';
      await run(rt, b, 0.1);
      final id = r.of<StartEvent>().single.id;
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 2);
      // Frozen: the 0.3 s play time hasn't run out (no stop, no restart).
      expect(r.of<StopChannel>(), isEmpty);
      expect(paused(r), [(id, true)]);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.1);
      expect(paused(r), [(id, true), (id, false)]);
      expect(r.of<StopChannel>(), isEmpty);
    });

    test('an event emitter pauses below scene time scale 0.01, whatever the '
        'bottom scene', () async {
      manifest([
        {
          'name': 'audio_event_emitter_Amb',
          'kind': 'other',
          'skeleton': null,
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000001'),
            'Sound Event Emitter - Play': true,
            'Sound Event Emitter - Event is Looping': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
      ]);
      final (rt, b, r, sc, _) = pauseSetup();
      sc
        ..of['audio_event_emitter_Amb'] = 'adv_x.scene'
        ..bottom = 'ui_bg.scene';
      await run(rt, b, 0.1);
      final id = r.of<StartEvent>().single.id;
      expect(paused(r), isEmpty);
      sc.scale['adv_x.scene'] = 0;
      await run(rt, b, 0.1);
      sc.scale['adv_x.scene'] = 1;
      await run(rt, b, 0.1);
      expect(paused(r), [(id, true), (id, false)]);
    });
  });
}
