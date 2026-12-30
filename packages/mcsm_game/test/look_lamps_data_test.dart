@Tags(['slicedata'])
library;

import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// A frame source whose camera stands at [eye] and looks along +z, or is the
/// scene's own.
class _Source extends RuntimeFrameSource {
  _Source(super.runtime, this.eye, {required super.cameraView, super.step});
  final List<double>? eye;

  @override
  CameraState? get camera {
    final c = super.camera, at = eye;
    if (c == null || at == null) return c;
    return CameraState(
      agent: 'free camera',
      keys: c.keys,
      position: at,
      rotation: const [0, 0, 0, 1],
      fovDegrees: 60,
      near: c.near,
      far: c.far,
    );
  }
}

/// The lamps of real scenes that follow the game's own glow.
void main() {
  tearDown(FrameLooks.clear);

  /// The plan of the debug scene [script] of [slice] after [at] seconds and
  /// [lua], with the vibrant look or without one.
  Future<FramePlan> plan(
    String slice,
    String script,
    double at, {
    String? command,
    String? lua,
    bool look = true,
    List<double>? eye,
  }) async {
    FrameLooks.register(vibrantLook('../../mods/vibrant', data: 'none'));
    readLampsAtOnce = true;
    final g = GameSession(
      slice,
      timeSeed: fixedTimeSeed,
      dt: 1 / 60,
      log: (_) {},
    )..controls.focused = true;
    g.bootDebugEntry(g.bootEpisodeSet, script, command);
    CameraView? view(String name) {
      final cam = g.scenes.scene(name)?.camera;
      if (cam == null) return null;
      final clip = cameraClipPlanes(g, cam);
      return CameraView(
        cam.name,
        cameraFov(g, cam),
        near: clip.near,
        far: clip.far,
      );
    }

    String? shown() => firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    final source = _Source(
      g.runtime,
      eye,
      cameraView: () => view(shown() ?? ''),
      step: 1 / 60,
    );
    final prefs = RenderPrefs.fromPrefs({if (look) FrameLooks.key: vibrantId});
    final s2 = sliceSeasonName(slice) == 's2';
    final particles = s2
        ? null
        : await RuntimeParticles.create(
            g.runtime,
            (_, entry) => g.scenes.agentOf(entry)?.alive ?? false,
            slice: slice,
            agents: g.runtime.slice.allAgents,
          );
    source.particleEmitters = particles;
    final builder = s2
        ? EffectPasses(ShaderIndex.load(slice)!, prefs: prefs)
        : FrameBuilder(LookPasses(slice)..prefs = prefs);
    var said = false;
    while (g.runtime.time < at) {
      if (lua != null && !said && g.runtime.time > at - 1) {
        g.runMain(lua);
        said = true;
      }
      g.tick(1 / 60);
      particles
        ?..frameApplied()
        ..step(1 / 60);
      source.scene = shown();
    }
    particles?.beginBuild();
    if (!s2) (builder as FrameBuilder).look.shown = source.scene;
    return switch (builder) {
      final EffectPasses b => b.build(source)!,
      final FrameBuilder b => b.build(source)!,
      _ => throw StateError('no builder'),
    };
  }

  /// The first block [name] of the plan's draws, or null.
  Float32List? block(FramePlan plan, String name) {
    for (final p in plan.passes) {
      if (p is! RenderPassPlan) continue;
      for (final d in p.allDraws) {
        final b = d.pixelResources.blocks[name];
        if (b != null) return Float32List.sublistView(plan.block(b));
      }
    }
    return null;
  }

  final ep103 = convertedSlice('ep103_male', season: 's1');
  final ep104 = convertedSlice('ep104_male', season: 's1');
  final ep205 = convertedSlice('ep205_male', season: 's2');
  String? skipOf(String s) =>
      SliceOverlays.playable(s) ? null : 'no slice at $s';

  // The rows of the block Lamps, as `bodies/sunlit_lamps.glsl` has them.
  List<List<double>> rows(Float32List b, int from) => [
    for (var i = 0; i < b[2]; i++)
      b.sublist(4 + from * 128 + 4 * i, 8 + from * 128 + 4 * i),
  ];

  test('an amulet lights while its gems glow, in their colour', () async {
    // The gems for cyan and white glow at the scene's start.
    final glows = block(await plan(ep103, 'SorenGrinder', 3), 'Lamps')!;
    final near = [
      for (final (i, r) in rows(glows, 0).indexed)
        if ((r[3] - 1 / 4).abs() < 0.2 && rows(glows, 2)[i][3] < 4)
          rows(glows, 1)[i],
    ];
    expect(near.where((c) => c[1] > c[0] && c[2] > c[0]), isNotEmpty);
    // The next shot, in which they are dark.
    final dark = block(await plan(ep103, 'SorenGrinder', 8), 'Lamps')!;
    expect(dark[2], lessThan(glows[2]));
  }, skip: skipOf(ep103));

  test('the beams of a beacon light in their colours', () async {
    final b = block(
      await plan(
        ep104,
        'VillagePyramidBeacon',
        6,
        command: "LogicSet('Act', 3)",
        // Above the ground, before the upper part of the beams.
        eye: const [-1.5, 30, -12],
        lua:
            'AgentHide("obj_beamBeaconNonSegmentedRed", false) '
            'AgentHide("obj_beamBeaconNonSegmentedGreen", false)',
      ),
      'Lamps',
    )!;
    final beams = [
      for (final (i, r) in rows(b, 2).indexed)
        if (r[3] >= 4) (way: r, colour: rows(b, 1)[i]),
    ];
    expect(beams, isNotEmpty, reason: '${b.sublist(0, 4)}');
    for (final (:way, :colour) in beams) {
      expect(way[1], greaterThan(50));
      // Without a shadow, and with the radius of the beam, a quarter of a block.
      expect(colour[3], -1.25);
    }
  }, skip: skipOf(ep104));

  test(
    'the beams of a clustered scene light and are off without a look',
    () async {
      Uint32List list(FramePlan p) => Uint32List.sublistView(
        block(p, 'BufferLightEnvData_High') ?? Float32List(0),
      );
      // The rows with the words of a glowing block that have a way.
      int beams(Uint32List w) => [
        for (var i = 0; i < w.length ~/ 32 && i < 128; i++)
          if (w[1024 + 4 * i + 1] == 0xffffffff &&
              w[512 + 4 * i + 3] != 0 &&
              w[1024 + 4 * i + 2] == 0)
            i,
      ].length;
      const act = 'LogicSet( kAct, 2 )';
      final on = list(
        await plan(ep205, 'BeaconTownTwistedNight', 8, command: act),
      );
      expect(beams(on), greaterThan(0));
      final off = list(
        await plan(
          ep205,
          'BeaconTownTwistedNight',
          8,
          command: act,
          look: false,
        ),
      );
      expect([
        for (var i = 0; i < 128; i++)
          if (off[1024 + 4 * i + 1] == 0xffffffff) i,
      ], isEmpty);
    },
    skip: skipOf(ep205),
  );
}
