@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:test/test.dart';

/// The scene warm-up the player runs when a scene comes on screen
/// (S2FrameBuilder.sceneDraws): it lists the draws of every agent with
/// meshes, hidden ones too, as the exe reads a whole scene in its blocking
/// open, and leaves the frames it is run before unchanged; the frame after
/// it has no agent left to prepare.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      mcsmPath('converted/s2/slices/adv_orderHallTreasureRoom201');
  final skip = !File('$slice/manifest.json').existsSync()
      ? 'no S2 slice at $slice'
      : false;
  final episode =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      mcsmPath('converted/s2/slices/ep201');
  final skipEpisode = !File('$episode/manifest.json').existsSync()
      ? 'no Ep201 slice at $episode'
      : false;

  test('every agent warms, hidden ones too, and the frame is the same', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    expect(source.camera, isNotNull, reason: 'a camera shows');

    final index = S2ShaderIndex.load(slice)!;
    final warmed = S2FrameBuilder(index);
    final plain = S2FrameBuilder(index);
    final draws = warmed.sceneDraws(source);
    final agents = {for (final d in draws) d.label.split('/').first};
    final hidden = {
      for (final a in source.agents)
        if (!a.visible && a.meshes.isNotEmpty) a.name,
    };
    expect(hidden, isNotEmpty, reason: 'the scene has hidden agents');
    final drawsHidden = hidden.intersection(agents);
    expect(drawsHidden, isNotEmpty, reason: 'hidden agents warm: $hidden');

    String json(S2FramePlan p) =>
        jsonEncode(planToJson(p, (bytes) => base64.encode(bytes)));
    final a = warmed.build(source)!;
    final b = plain.build(source)!;
    expect(json(a), json(b), reason: 'the warm-up leaves the frame alone');
    expect(warmed.potentialDraws, isEmpty, reason: 'nothing left to prepare');
    expect(plain.potentialDraws, isNotEmpty);
  }, skip: skip);

  // BeaconTown holds the struggle QTE's in-world prompts, hidden, whose
  // `Render EnvLight Group` is eLightEnvGroup_None (-2): they warm with the
  // rest and draw without a light environment (zeros in its blocks).
  // [formats/s2/lighting.md "Light groups"]
  test('BeaconTown warms, its prompts without a light group too', () {
    final source = _entered(episode, 'BeaconTown');
    const prompt = 'ui_quicktimeEventInworld_struggleMash';
    final keys = source.agents.firstWhere((a) => a.name == prompt).keys;
    expect(s2Enum(keys, 'Render EnvLight Group', 0), -2);

    final index = S2ShaderIndex.load(episode)!;
    final draws = S2FrameBuilder(index).sceneDraws(source);
    final main = [
      for (final d in draws)
        if (d.label.startsWith('$prompt/') && d.pixel != null) d,
    ];
    expect(main, isNotEmpty, reason: 'the prompt warms');
    for (final d in draws) {
      expect(d.vertexResources.blocks, isEmpty, reason: 'no blocks to warm');
      expect(d.pixelResources.blocks, isEmpty, reason: 'no blocks to warm');
    }
  }, skip: skipEpisode);

  test('a warm-up a few agents at a time lists what one at once does, '
      'and the frame is the same', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    final index = S2ShaderIndex.load(slice)!;
    String labels(List<S2DrawPlan> ds) =>
        [for (final d in ds) '${d.label} ${d.vertex} ${d.pixel}'].join('\n');
    final whole = S2FrameBuilder(index).sceneDraws(source);
    final paced = S2FrameBuilder(index);
    final plain = S2FrameBuilder(index);
    final warm = paced.warmScene(source, own: true)!;
    final parts = <S2DrawPlan>[];
    var chunks = 0;
    while (!warm.done) {
      parts.addAll(warm.next(budgetMs: 0));
      chunks++;
    }
    expect(chunks, greaterThan(1));
    expect(labels(parts), labels(whole));
    String json(S2FramePlan p) =>
        jsonEncode(planToJson(p, (bytes) => base64.encode(bytes)));
    expect(json(paced.build(source)!), json(plain.build(source)!));
    expect(paced.potentialDraws, isEmpty, reason: 'nothing left to prepare');
  }, skip: skip);
}

/// A session of [slice] entered at [script] by the debug menu, 90 frames
/// on, and the shown scene's frame source.
S2RuntimeFrameSource _entered(String slice, String script) {
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, null);
  g.controls.focused = true;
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

  List<({String name, bool hidden, int renderPriority})> scenes() => [
    for (final s in g.scenes.active)
      (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
  ];
  String? shown() => firstDrawn3dScene(g.runtime.slice, scenes());
  final source = S2RuntimeFrameSource(
    g.runtime,
    cameraView: () =>
        g.runtime.camera.current ??
        switch (shown()) {
          final n? => view(n),
          null => null,
        },
    step: 0.0333333,
  );
  for (var i = 0; i < 90; i++) {
    g.tick();
  }
  return source..scene = shown();
}
