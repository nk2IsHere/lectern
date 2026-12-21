@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// [plan] as JSON without the places the batched skinning gives its meshes
/// (mesh_skin_batch.dart): a builder appends a mesh's source vertices and
/// its output range on the mesh's first use, so a warmed builder, which has
/// listed every agent, keeps the same meshes at other places in larger
/// buffers than one that has only drawn the frame. Left out: the output
/// buffer's size, the sources, each mesh row's source and output bases
/// (its first two words of twelve) and the draws' offsets into the output.
String _withoutSkinPlaces(FramePlan plan) {
  const out = 'skin:batch';
  final json = planToJson(plan, (bytes) => base64.encode(bytes));
  (json['buffers']! as Map).remove(out);
  void walk(Object? o) {
    if (o is List) {
      o.forEach(walk);
    } else if (o is Map) {
      if (o['buffer'] == out) o['offset'] = 0;
      if (o['RawSkinMeshes'] case {'inline': final String rows}) {
        final words = Uint32List.sublistView(base64.decode(rows));
        for (var row = 0; row + 12 <= words.length; row += 12) {
          words[row] = words[row + 1] = 0;
        }
        o['RawSkinMeshes'] = {
          'inline': base64.encode(Uint8List.sublistView(words)),
        };
        o.remove('RawSkinSources');
      }
      o.values.forEach(walk);
    }
  }

  walk(json);
  return jsonEncode(json);
}

/// The scene warm-up the player runs when a scene comes on screen
/// (EffectPasses.sceneDraws): it lists the draws of every agent with
/// meshes, hidden ones too, as the exe reads a whole scene in its blocking
/// open, and leaves the frames it is run before unchanged; the frame after
/// it has no agent left to prepare.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no S2 slice at $slice'
      : false;
  final episode =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skipEpisode = !SliceOverlays.playable(episode)
      ? 'no Ep201 slice at $episode'
      : false;

  test('every agent warms, hidden ones too, and the frame is the same', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    expect(source.camera, isNotNull, reason: 'a camera shows');

    final index = ShaderIndex.load(slice)!;
    final warmed = EffectPasses(index);
    final plain = EffectPasses(index);
    final draws = warmed.sceneDraws(source);
    final agents = {for (final d in draws) d.label.split('/').first};
    final hidden = {
      for (final a in source.agents)
        if (!a.visible && a.meshes.isNotEmpty) a.name,
    };
    expect(hidden, isNotEmpty, reason: 'the scene has hidden agents');
    final drawsHidden = hidden.intersection(agents);
    expect(drawsHidden, isNotEmpty, reason: 'hidden agents warm: $hidden');

    final a = warmed.build(source)!;
    final b = plain.build(source)!;
    expect(
      _withoutSkinPlaces(a),
      _withoutSkinPlaces(b),
      reason: 'the warm-up leaves the frame alone',
    );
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
    expect(keyEnum(keys, 'Render EnvLight Group', 0), -2);

    final index = ShaderIndex.load(episode)!;
    final draws = EffectPasses(index).sceneDraws(source);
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

  test('a warm-up a few draws at a time lists what one at once does, '
      'and the frame is the same', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    final index = ShaderIndex.load(slice)!;
    String labels(List<DrawPlan> ds) =>
        [for (final d in ds) '${d.label} ${d.vertex} ${d.pixel}'].join('\n');
    final whole = EffectPasses(index).sceneDraws(source);
    final paced = EffectPasses(index);
    final plain = EffectPasses(index);
    final warm = paced.warmScene(source, own: true)!;
    final parts = <DrawPlan>[];
    var chunks = 0, split = 0;
    String agentOf(DrawPlan d) => d.label.split('/').first;
    while (!warm.done) {
      final chunk = warm.next(budgetMs: 0);
      // An agent whose draws go on in this chunk from the last one.
      if (parts.isNotEmpty &&
          chunk.isNotEmpty &&
          agentOf(chunk.first) == agentOf(parts.last)) {
        split++;
      }
      parts.addAll(chunk);
      chunks++;
    }
    expect(chunks, greaterThan(1));
    expect(split, greaterThan(0), reason: 'an agent is listed in pieces');
    expect(labels(parts), labels(whole));
    String json(FramePlan p) =>
        jsonEncode(planToJson(p, (bytes) => base64.encode(bytes)));
    expect(json(paced.build(source)!), json(plain.build(source)!));
    expect(paced.potentialDraws, isEmpty, reason: 'nothing left to prepare');
  }, skip: skip);
}

/// A session of [slice] entered at [script] by the debug menu, 90 frames
/// on, and the shown scene's frame source.
RuntimeFrameSource _entered(String slice, String script) {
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
  final source = RuntimeFrameSource(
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
