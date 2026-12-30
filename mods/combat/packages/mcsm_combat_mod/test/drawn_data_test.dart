@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

import 'places.dart';
import 'street.dart';

/// Whether the renderer draws each thing of the mod, in each of its places.
void main() {
  setUpAll(() {
    registerStreet();
    FriendsValues.tried = true;
  });
  tearDownAll(() => FriendsValues.tried = null);

  /// The frame of [g] as the renderer of its season builds it.
  FramePlan frameOf(GameSession g, String slice) {
    String? shown() => firstDrawn3dScene(g.runtime.slice, [
      for (final s in g.scenes.active)
        (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
    ]);
    final source = RuntimeFrameSource(
      g.runtime,
      cameraView: () {
        final cam = g.scenes.scene(shown() ?? '')?.camera;
        if (cam == null) return null;
        final clip = cameraClipPlanes(g, cam);
        return CameraView(
          cam.name,
          cameraFov(g, cam),
          near: clip.near,
          far: clip.far,
        );
      },
      texturesOf: (n) => switch (g.scenes.findAgent(n)) {
        final a? => g.textureOverridesOf(a),
        null => null,
      },
    )..scene = shown();
    final FramePlan? plan;
    if (sliceEngine(slice) == TracedExe.minecraft2) {
      final passes = EffectPasses(ShaderIndex.load(slice)!)..rows = true;
      plan = FrameBuilder(passes).build(source);
    } else {
      final look = LookPasses(slice)..shown = source.scene;
      plan = FrameBuilder(look).build(source);
    }
    return plan!;
  }

  /// The keys of the meshes that the renderer finds for [slice]: those of the
  /// cooked sets with the ones that it makes of borrowed meshes.
  Future<Set<String>> cookedOf(String slice) async {
    final sets = withLentMeshes(
      slicePulledSource(slice)!,
      await prepareLentMeshes(slice, log: (_) {}),
    );
    return {
      for (final n in sets.folders(''))
        if (sets.exists('$n/cooked.json'))
          ...((jsonDecode(utf8.decode(sets.read('$n/cooked.json')))
                      as Map)['meshes']
                  as Map)
              .keys
              .cast<String>(),
    };
  }

  /// Asks for the draws of all things in the first fight of [node] in [place],
  /// with one of each kind of [kinds] there.
  Future<void> check(
    Place place,
    String node, {
    List<String> kinds = const [],
    required List<String> has,
  }) async {
    final slice = convertedSlice(place.slice, season: place.season);
    final g = sessionIn(place, node);
    final kHearts = symbolOfLua('Health - Current');
    void frame() {
      g.tick(1 / 60);
      if (fightOf(g) case final f?) g.propsOf(f.player).set(kHearts, 10.0);
    }

    while (fightOf(g) == null && g.clock < 60) {
      frame();
    }
    final f = fightOf(g)!;
    for (var i = 0; i < 60; i++) {
      frame();
    }
    for (final (i, k) in kinds.indexed) {
      f.tells.comes(k, f.x + 2.0 * i - 2, f.y, f.z - 6, health: 4);
    }
    for (var i = 0; i < 60; i++) {
      frame();
    }
    final kMesh = symbolOfLua('D3D Mesh'), kAll = symbolOfLua('D3D Mesh List');
    bool hasMesh(GameAgent a) {
      final p = g.propsOf(a), all = p.get(kAll)?.value;
      return all is List && all.isNotEmpty ||
          p.get(kMesh) != null && p.get(kMesh)!.value != '';
    }

    final own = RegExp(
      r'^freeCombat_\d+[a-z]|^freeCombat_suit|_hat$|_thing\d$',
    );
    final things = [
      for (final a in f.player.scene.agents)
        if (a.alive && own.hasMatch(a.name) && hasMesh(a)) a,
    ];
    for (final n in has) {
      expect(things.any((a) => a.name.contains(n)), isTrue, reason: n);
    }
    // All of them stand before the camera, each in a place of its own.
    final to = f.follow.yaw, sn = math.sin(to), cs = math.cos(to);
    for (final (i, a) in things.indexed) {
      show(g, a, true);
      if (a.parent != null) continue;
      final side = i % 15 - 7.0, up = 0.6 * (i ~/ 15);
      a.placeWorld(
        f.x + sn * 9 + cs * side * 0.6,
        f.y + up,
        f.z + cs * 9 - sn * side * 0.6,
        0,
        0,
        0,
        1,
      );
    }
    final plan = frameOf(g, slice);
    final draws = <String, List<DrawPlan>>{};
    for (final p in plan.passes.whereType<RenderPassPlan>()) {
      if (p.name != 'main' && p.name != 'gbuffer') continue;
      for (final d in p.allDraws) {
        final cut = d.label.indexOf('/');
        if (cut > 0) (draws[d.label.substring(0, cut)] ??= []).add(d);
      }
    }
    // The first season's renderer has a mesh from a cooked set alone, the
    // second's from its file too.
    final cooked = place.season == 's1' ? await cookedOf(slice) : null;
    for (final a in things) {
      final all = draws[a.name];
      expect(all, isNotNull, reason: 'no draw of ${a.name}');
      for (final d in all!) {
        final mesh = (d.geometry as DrawMeshGeometry).mesh;
        if (cooked != null) {
          expect(cooked, contains(mesh), reason: '${a.name} has $mesh');
        } else {
          final file = sliceGameFile(slice, 'meshes/$mesh.glb');
          expect(file, isNotNull, reason: '${a.name} has $mesh');
        }
        for (final t in d.pixelResources.textures.values) {
          if (t is! FileTexture) continue;
          final file = sliceGameFile(slice, texturePath(t.stem));
          expect(file, isNotNull, reason: '${a.name} has ${t.stem}');
        }
      }
    }
  }

  test('the renderer draws each thing of the horde', () async {
    await check(
      horde,
      'cs_fightSetup',
      kinds: ['ArmouredZombie', 'SmallZombie', 'SkeletonSpawn'],
      has: [
        ...['shield', 'arrow', 'earth', 'shard', 'block', 'chip', 'held'],
        ...['crack', 'machine'],
        ...['charge', 'flash', 'suit', '_hat', '_thing1', '_thing2'],
      ],
    );
  }, skip: noPlace(horde));

  test('the renderer draws each thing of the first night', () async {
    await check(
      wilderness,
      'cs_combatBegins',
      has: ['block', 'chip', 'crack', 'held'],
    );
  }, skip: noPlace(wilderness));

  test('the renderer draws each thing of the street', () async {
    await check(
      town,
      'cs_moreStrays',
      kinds: ['SmallZombie'],
      has: [
        ...['shield', 'bow', 'nock', 'arrow', 'block', 'chip', 'crack'],
        ...['held', '_hat'],
      ],
    );
  }, skip: noPlace(town));
}
