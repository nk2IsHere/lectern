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

/// The skin batch's places in [plan]: each draw's offset into its output
/// (`skin:batch`) and each mesh row's output base (its second word of
/// twelve, as _withoutSkinPlaces leaves them out).
(Set<int>, Set<int>) _skinPlaces(FramePlan plan) {
  const out = 'skin:batch';
  final json = planToJson(plan, (bytes) => base64.encode(bytes));
  final offsets = <int>{}, bases = <int>{};
  void walk(Object? o) {
    if (o is List) {
      o.forEach(walk);
    } else if (o is Map) {
      if (o['buffer'] == out && o['offset'] is int) {
        offsets.add(o['offset'] as int);
      }
      if (o['RawSkinMeshes'] case {'inline': final String rows}) {
        final words = Uint32List.sublistView(base64.decode(rows));
        for (var row = 0; row + 12 <= words.length; row += 12) {
          bases.add(words[row + 1]);
        }
      }
      o.values.forEach(walk);
    }
  }

  walk(json);
  return (offsets, bases);
}

/// What the builder and the frame source keep per agent is let go when a
/// scene's close takes its agents out of the game (the player's plan maker
/// calls EffectPasses.forgetAgents, RuntimeFrameSource.forgetAgents and
/// SliceAssets.forgetMeshes then): forgetting changes no plan, and the
/// agents count as new again, so a scene opened again lists their draws.
/// The batched skinning starts its places over then, so the plans compare
/// without them.
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no S2 slice at $slice'
      : false;

  test('forgetting agents and their meshes changes no plan', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    String plan() => _withoutSkinPlaces(builder.build(source)!);
    source.step = 0;
    plan();
    final kept = plan();
    expect(builder.potentialDraws, isEmpty, reason: 'every agent seen');

    final names = {for (final a in source.agents) a.name.toLowerCase()};
    final stems = <String>{};
    source.meshesOf(names, stems);
    expect(stems, isNotEmpty);
    expect(builder.forgetAgents(names), greaterThan(0));
    source.forgetAgents(names);
    expect(builder.assets.forgetMeshes(stems), greaterThan(0));
    expect(builder.census, contains('agentMemo'));

    expect(plan(), kept, reason: 'the same plan from memos made anew');
    expect(
      builder.potentialDraws,
      isNotEmpty,
      reason: 'the forgotten agents are new to the frames again',
    );
    expect(plan(), kept);
  }, skip: skip);

  test('agents that stay after a skinned one left read the places the '
      'batch writes', () {
    final source = _entered(slice, 'OrderHallTreasureRoom201');
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    source.step = 0;
    builder
      ..build(source)
      ..build(source);
    // Every other agent leaves, skinned ones among them: the batch starts
    // its places over, and the agents that stay must not read old ones.
    final names = <String>{};
    var i = 0;
    for (final a in source.agents) {
      if (a.meshes.isEmpty) continue;
      if ((i++).isEven) names.add(a.name.toLowerCase());
    }
    int placed() =>
        int.parse(RegExp(r'skin places (\d+)').firstMatch(builder.census)![1]!);
    final before = placed();
    builder.forgetAgents(names);
    source.forgetAgents(names);
    expect(builder.census, contains('skin places none'), reason: 'reset');
    for (var k = 0; k < 2; k++) {
      final (offsets, bases) = _skinPlaces(builder.build(source)!);
      expect(bases, isNotEmpty);
      expect(
        offsets.difference({for (final b in bases) b * 4}),
        isEmpty,
        reason: 'every skinned draw reads a place the batch writes',
      );
    }
    expect(placed(), lessThan(before), reason: 'only the agents that stay');
  }, skip: skip);

  test('a drawn agent that stays draws its meshes at their new places after '
      'one with a place left unseen', () {
    final (g, source) = _enteredWithSession(slice, 'OrderHallTreasureRoom201');
    final builder = EffectPasses(ShaderIndex.load(slice)!);
    source.step = 0;
    // The first frame lists every agent's draws, placing all of Jesse's
    // meshes (his hidden mouths too) and agents not drawn; the second keeps
    // his draws.
    builder
      ..build(source)
      ..build(source);
    final (before, _) = _skinPlaces(builder.build(source)!);
    // An agent with a place that the frame does not draw leaves the game:
    // the places start over and Jesse's drawn meshes are placed packed, so
    // his draws kept from before must be made again (Ep205 #34: Petra's
    // mouth meshes read places the batch no longer wrote and drew nothing).
    String? gone;
    for (final a in source.agents.toList()) {
      if (a.name == 'Jesse' || a.meshes.isEmpty) continue;
      builder.forgetAgents({a.name.toLowerCase()});
      if (builder.census.contains('skin places none')) {
        gone = a.name;
        break;
      }
    }
    expect(gone, isNotNull, reason: 'an undrawn agent with a place');
    g.lua.sm.doString('AgentDestroy("$gone")');
    g.tick();
    source.forgetAgents({gone!.toLowerCase()});
    for (var k = 0; k < 2; k++) {
      final (offsets, bases) = _skinPlaces(builder.build(source)!);
      expect(offsets, isNotEmpty);
      expect(
        offsets.difference({for (final b in bases) b * 4}),
        isEmpty,
        reason: 'every kept skinned draw reads a place the batch writes',
      );
      expect(offsets, isNot(before), reason: 'the meshes placed anew');
    }
  }, skip: skip);
}

RuntimeFrameSource _entered(String slice, String script) =>
    _enteredWithSession(slice, script).$2;

(GameSession, RuntimeFrameSource) _enteredWithSession(
  String slice,
  String script,
) {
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
  return (g, source..scene = shown());
}
