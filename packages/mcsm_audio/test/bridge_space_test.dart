// The audio bridge's space: the listener, 3D emitters, footsteps and the
// bottom scene's reverb.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

import 'support/bridge_fixture.dart';

void main() {
  useSliceFixture();

  // 0x78dcc0 / 0x9d6940: the listener is the listener interface's Listener
  // Agent (no camera here); the emitter sounds at its agent's position,
  // relative to the listener's frame (x along forward × up: +x is left).
  // A player origin moves it to the origin's distance along the
  // listener's direction to it (0x7a63c0).
  for (final origin in [false, true]) {
    test('a 3D emitter is placed relative to the listener'
        '${origin ? ' and moved by the player origin' : ''}', () async {
      manifest([
        {
          'name': 'torch',
          'kind': 'other',
          'skeleton': null,
          'translation': [3, 0, 0],
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000004'),
            'Sound Event Emitter - Play': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
        {
          'name': 'ear',
          'kind': 'other',
          'skeleton': null,
          'translation': [0, 0, 0],
        },
        {
          'name': 'feet',
          'kind': 'other',
          'skeleton': null,
          'translation': [0, 0, 6],
        },
        {
          'name': 'audio_listener_interface_adv_x',
          'kind': 'other',
          'skeleton': null,
          'keys': {
            'Sound Listener - Listener Agent': 'ear',
            if (origin) 'Sound Listener - Player Origin': 'feet',
          },
          'props': ['module_sound_listener_interface.prop'],
        },
      ]);
      final (rt, b, r) = setup();
      await run(rt, b, 0.1);
      final s = r.of<StartEvent>().single;
      expect(s.path, 'event:/torch');
      final p = r.of<SetSpatial>().last;
      expect(p.id, s.id);
      expect(p.azimuth, closeTo(-90, 1e-9));
      expect(p.distance, closeTo(origin ? 6.7082039 : 3, 1e-6));
      // Sent once: nothing moves.
      expect(r.of<SetSpatial>(), hasLength(1));
    });
  }

  // 0x78dcc0: with no listener agent the listener is the bottom scene's
  // camera (Scene::GetCamera), which a game host names (an episode's
  // runtime camera director follows none); it moves with the camera.
  test(
    'the listener is the host scene\'s camera and follows a camera change',
    () async {
      manifest([
        {
          'name': 'torch',
          'kind': 'other',
          'skeleton': null,
          'translation': [3, 0, 0],
          'keys': {
            'Sound Event Emitter - Event Name': eventName('dddd000000000004'),
            'Sound Event Emitter - Play': true,
          },
          'props': ['module_soundevent_emitter.prop'],
        },
        {
          'name': 'cam_walk',
          'kind': 'camera',
          'skeleton': null,
          'translation': [0, 0, -4],
        },
        {
          'name': 'cam_close',
          'kind': 'camera',
          'skeleton': null,
          'translation': [3, 0, -2],
        },
      ]);
      final rt = Runtime(SliceIndex(fx.path));
      final r = Recorder();
      final sc = FakeScenes()..camera = 'cam_walk';
      final b = AudioBridge(rt, banks(), r, symbols: symbols, scenes: sc);
      await run(rt, b, 0.1);
      expect(r.of<SetSpatial>().last.distance, closeTo(5, 1e-6));
      sc.camera = 'cam_close';
      await run(rt, b, 0.1);
      expect(r.of<SetSpatial>().last.distance, closeTo(2, 1e-6));
    },
  );

  // Footsteps2 (0x804940 → 0x8046a0): the game queues a footstep; the
  // bridge plays its bank's event once at the foot's position with the
  // module's volume and never stops it (the handle is dropped).
  test('a footstep plays its event once at the foot with its volume', () async {
    manifest([
      {
        'name': 'ear',
        'kind': 'other',
        'skeleton': null,
        'translation': [0, 0, 0],
      },
      {
        'name': 'audio_listener_interface_adv_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {'Sound Listener - Listener Agent': 'ear'},
        'props': ['module_sound_listener_interface.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.05);
    rt.footsteps.add(
      const FootstepSound('Jesse', 'adv_x', 'dddd000000000004', [3, 0, 0], 0.5),
    );
    b.update();
    expect(rt.footsteps, isEmpty);
    final s = r.of<StartEvent>().single;
    expect(s.path, 'event:/torch');
    expect(r.of<SetVolume>().single.volume, 0.5);
    final p = r.of<SetSpatial>().single;
    expect(p.id, s.id);
    expect(p.azimuth, closeTo(-90, 1e-9));
    expect(p.distance, closeTo(3, 1e-9));
    await run(rt, b, 1);
    expect(r.of<StartEvent>(), hasLength(1));
    expect(r.of<StopChannel>(), isEmpty);
  });

  test('reverb: the interface snapshot plays with Intensity = 100 × Sound '
      'Reverb - Intensity', () async {
    manifest([
      {
        'name': 'audio_reverb_interface_x',
        'kind': 'other',
        'skeleton': null,
        'keys': {
          'Sound Reverb - Snapshot': eventName('eeee000000000001'),
          'Sound Reverb - Intensity': 0.3,
        },
        'props': ['module_sound_reverb_interface.prop'],
      },
    ]);
    final (rt, b, r) = setup();
    await run(rt, b, 0.2);
    expect(r.of<StartSnapshot>().single.path, 'snapshot:/Room');
    expect(r.of<SetSnapshotParameter>().first.value, closeTo(30, 1e-6));
  });

  test('reverb: an episode has a reverb interface per scene and only the '
      'bottom scene\'s plays (0x791b60 reads the bottom scene\'s +0x3c8); a '
      'new bottom scene swaps the snapshot', () async {
    Map<String, Object?> verb(String name, String sym) => {
      'name': name,
      'kind': 'other',
      'skeleton': null,
      'keys': {'Sound Reverb - Snapshot': eventName(sym)},
      'props': ['module_sound_reverb_interface.prop'],
    };
    manifest([
      verb('audio_reverb_interface_a', 'eeee000000000001'),
      verb('audio_reverb_interface_b', 'eeee000000000002'),
    ]);
    final rt = Runtime(SliceIndex(fx.path));
    final r = Recorder();
    final sc = FakeScenes()
      ..of['audio_reverb_interface_a'] = 'adv_a.scene'
      ..of['audio_reverb_interface_b'] = 'adv_b.scene'
      ..bottom = 'adv_b.scene';
    final b = AudioBridge(
      rt,
      banks(),
      r,
      symbols: {...symbols, 'eeee000000000002': 'snapshot:/Verb'},
      scenes: sc,
    );
    await run(rt, b, 0.2);
    expect([for (final s in r.of<StartSnapshot>()) s.path], ['snapshot:/Verb']);
    sc.bottom = 'adv_a.scene';
    await run(rt, b, 0.2);
    expect(
      [for (final s in r.of<StartSnapshot>()) s.path],
      ['snapshot:/Verb', 'snapshot:/Room'],
    );
    expect(r.of<StopSnapshot>(), hasLength(1));
    // No reverb interface in the bottom scene: none plays.
    sc.bottom = 'ui_menu.scene';
    await run(rt, b, 0.2);
    expect(r.of<StopSnapshot>(), hasLength(2));
  });
}
