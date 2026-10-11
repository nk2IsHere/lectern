import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_scene/fscene.dart';
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show FileAssetBundle;
import 'package:vector_math/vector_math.dart';

import 'materials.dart';

class _Draw {
  _Draw(this.node, this.material, this.tt, this.misc);
  final Node node;
  final PreprocessedMaterial material;
  final TtMaterial tt;

  /// `misc` with its exposure lane updated per frame.
  final Vector4 misc;
}

class _Object {
  _Object(this.look);
  final LookObject look;
  final draws = <_Draw>[];
  Node? agentNode, lightEnvNode;
  double? exposure;
}

/// S1's look on a loaded slice: [attach] swaps every Telltale mesh material
/// for a TtMesh material before the root is mounted (flutter_scene picks up
/// no swap after mount); [update] feeds them GameApp.exe's per-frame
/// constants (lights, SH, composer, exposure) after the scene binding has
/// applied the frame. The caller sets `toneMapping = linear`, `exposure = 1`
/// and `environment = EnvironmentMap.empty()` on the scene (gamma-space
/// output, research/2026-10-10/sp3e/REPORT-look-re.md §1).
class LookBinding {
  LookBinding._(
    this.frame,
    this._objects,
    this._nodes,
    this.composer,
    this._rig,
  );

  final LookFrame frame;
  final List<_Object> _objects;
  final Map<String, Node> _nodes;
  final LightComposer? composer;
  final Node? _rig;
  double _exposure = 1;

  int get objects => _objects.length;

  /// The light/SH parameters last packed for [agent]'s group [group] (tests).
  Map<String, Vector4>? debugPacked(String agent, String group) =>
      _packed['$agent|$group'];
  final _packed = <String, Map<String, Vector4>>{};
  int get draws => _objects.fold(0, (n, o) => n + o.draws.length);

  static Future<LookBinding> attach(
    Node root,
    LookFrame frame, {
    required void Function(String) warn,
  }) async {
    final slice = frame.slice.root;
    final mats = <String, TtMaterial>{};
    for (final d in ['meshes', 'rigs']) {
      final dir = Directory('$slice/$d');
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync()) {
        if (f.path.endsWith('.glb')) mats.addAll(TtMaterial.readGlb(f.path));
      }
    }
    final nodes = <String, Node>{};
    final objects = <String, _Object>{};
    final unsupported = <String, Set<String>>{};
    var kept = 0;
    final bundle = FileAssetBundle();
    final textures = <String, gpu.Texture>{};
    Future<gpu.Texture> file(String path) async =>
        textures[path] ??= (await Texture2D.fromAsset(
          path,
          content: TextureContent.data,
          sampling: const TextureSampling(mipmaps: false),
          bundle: bundle,
        )).sampledTexture!;
    final scene = frame.scene;
    final fog = (
      enabled: scene.fogEnabled,
      near: scene.fogNear,
      far: scene.fogFar,
      color: scene.fogColor,
    );

    Future<void> walk(Node n, String? agent, Node? agentNode) async {
      nodes.putIfAbsent(n.name.toLowerCase(), () => n);
      for (final c in n.getComponents<ForeignComponent>()) {
        if (c.spec.type == 'telltale.agent') {
          agent = n.name;
          agentNode = n;
        }
      }
      final mesh = n.mesh;
      if (mesh != null && agent != null) {
        for (final prim in mesh.primitives) {
          final old = prim.material;
          final tt = mats[old.name];
          if (tt == null) {
            kept++;
            continue;
          }
          for (final u in tt.unsupported) {
            (unsupported[u] ??= {}).add(tt.name);
          }
          final look = frame.agent(agent);
          final group = look.groupFor(tt.diffuseTexture);
          final o = objects.putIfAbsent(
            '$agent|$group',
            () => _Object(
              LookObject(
                agent!,
                group,
                lightmapped: tt.family == Family.lightmapped,
              ),
            )..agentNode = agentNode,
          );
          final m = await loadTtMaterial(blend: tt.blend);
          final p = materialParams(
            family: tt.family,
            alphaTest: tt.alphaTest,
            vertexColor: tt.vertexColor,
            lightmapScale: tt.lightmapScale,
            lightmapOnUv1: tt.lightmapUvSet == 1,
            materialDiffuse: tt.diffuseColor,
            materialAmbient: tt.ambientColor,
            agent: look,
            sceneFog: fog,
            emissiveIntensity: tt.emissive == null ? 0 : emissiveIntensity,
            exposure: 1,
          );
          for (final MapEntry(:key, :value) in p.entries) {
            m.parameters.setVec4(key, value);
          }
          if (old is PhysicallyBasedMaterial) {
            final src = old.baseColorTexture;
            final t = src?.sampledTexture;
            if (src != null && t != null) {
              m.parameters.setTexture(
                'diffuse_map',
                t,
                sampler: gpu.SamplerOptions(
                  minFilter: gpu.MinMagFilter.nearest,
                  magFilter: gpu.MinMagFilter.nearest,
                  mipFilter: gpu.MipFilter.nearest,
                  widthAddressMode: src.sampledSampler.widthAddressMode,
                  heightAddressMode: src.sampledSampler.heightAddressMode,
                ),
              );
            }
          }
          if (tt.lightmap case final lm?) {
            m.parameters.setTexture(
              'light_map',
              await file(lm),
              sampler: gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.linear,
                magFilter: gpu.MinMagFilter.linear,
                widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
                heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
              ),
            );
          }
          if (tt.emissive case final em?) {
            m.parameters.setTexture(
              'emissive_map',
              await file(em),
              sampler: gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.nearest,
                magFilter: gpu.MinMagFilter.nearest,
              ),
            );
          }
          m.doubleSided = old.doubleSided;
          prim.material = m;
          o.draws.add(_Draw(n, m, tt, p['misc']!));
        }
      }
      for (final c in n.children) {
        await walk(c, agent, agentNode);
      }
    }

    await walk(root, null, null);
    for (final o in objects.values) {
      final name = frame.agent(o.look.agent).lightEnvNode.toLowerCase();
      o.lightEnvNode = _find(o.agentNode, name);
    }
    for (final MapEntry(:key, :value) in unsupported.entries) {
      warn(
        'look: $key on ${value.length} materials is not drawn yet (plan 3e2)',
      );
    }
    warn('look: shadows are not drawn yet (plan 3e2)');
    if (kept > 0) warn('look: $kept primitives keep their PBR material');

    LightComposer? composer;
    final rig = nodes['lightrig_rig'];
    if (rig != null) {
      final t = telltaleTransform(rig.globalTransform);
      double readNum(String key, double d) =>
          switch (frame.valueOf('lightrig_rig', key)) {
            final num n => n.toDouble(),
            _ => d,
          };
      composer = LightComposer(
        rigPosition: t.position,
        rigRotation: t.rotation,
        keyClamp: readNum('CamLightComposer - Key Clamp Angle Degrees', 60),
        fillClamp: readNum('CamLightComposer - Fill Clamp Angle Degrees', 80),
        cutSpeed: readNum(
          'CamLightComposer - Cam Cut Detection Velocity Units/Second',
          150,
        ),
      );
    }
    return LookBinding._(frame, objects.values.toList(), nodes, composer, rig);
  }

  static Node? _find(Node? n, String name) {
    if (n == null) return null;
    if (n.name.toLowerCase() == name) return n;
    for (final c in n.children) {
      final f = _find(c, name);
      if (f != null) return f;
    }
    return null;
  }

  /// sMaterialEmissiveIntensity = 2 × the agent's texture-instance key
  /// "Light Intensity Emissive", which defaults to 1 and no S1 prop sets
  /// (research/2026-10-10/sp3e2/REPORT-shadows-specular.md "Texture fields").
  static const emissiveIntensity = 2.0;

  /// Microseconds spent in [update] phases (refresh, lights+composer,
  /// solve, apply) and the frames counted.
  final timing = List<int>.filled(4, 0);
  int timedFrames = 0;

  /// One frame, after the scene binding applied the runtime's state.
  void update({required String? activeCamera, required double dt}) {
    final sw = Stopwatch()..start();
    var mark = 0;
    void lap(int i) {
      final now = sw.elapsedMicroseconds;
      timing[i] += now - mark;
      mark = now;
    }

    timedFrames++;
    frame.refresh();
    lap(0);
    final cam = activeCamera == null
        ? null
        : _nodes[activeCamera.toLowerCase()];
    if (cam != null) {
      double readNum(String key, double d) =>
          switch (frame.valueOf(activeCamera!, key)) {
            final num n => n.toDouble(),
            _ => d,
          };
      _exposure = math.pow(2, readNum('Exposure', 0)).toDouble();
      final c = composer;
      final rig = _rig;
      if (c != null && rig != null) {
        final t = telltaleTransform(cam.globalTransform);
        final on = frame.valueOf(
          activeCamera!,
          'CamLightComposer - Light Compose On',
        );
        c.update(
          ComposerCamera(
            activeCamera,
            t.position,
            t.rotation,
            readNum('Field of View', 60) * readNum('Field of View Scale', 1),
            lightComposeOn: on is bool ? on : null,
          ),
          dt,
        );
        final world = mirrorTransform(
          Matrix4.identity()
            ..setRotation(rotationOf(c.rigRotation))
            ..setTranslation(c.rigPosition),
        );
        final parent = rig.parent?.globalTransform ?? Matrix4.identity();
        rig.localTransform = Matrix4.inverted(parent) * world;
      }
    }
    for (final l in frame.lights) {
      final n = _nodes[l.name.toLowerCase()];
      if (n == null) continue;
      final t = telltaleTransform(n.globalTransform);
      l
        ..position = t.position
        ..direction = exeRotate(t.rotation, Vector3(0, 0, 1));
    }
    lap(1);
    for (final o in _objects) {
      _bound(o);
      final env = o.lightEnvNode ?? o.agentNode;
      final p = env == null
          ? null
          : telltaleTransform(env.globalTransform).position;
      final packed = packLighting(frame.solve(o.look, lightEnvPoint: p));
      final id = '${o.look.agent}|${o.look.group}';
      final last = _packed[id];
      _packed[id] = packed;
      lap(2);
      // Only what changed reaches the materials (most objects are static
      // between camera cuts; every write re-uploads a uniform block).
      final changed = [
        for (final MapEntry(:key, :value) in packed.entries)
          if (last == null || last[key] != value) key,
      ];
      final exposureChanged = o.exposure != _exposure;
      o.exposure = _exposure;
      if (changed.isNotEmpty || exposureChanged) {
        for (final d in o.draws) {
          for (final k in changed) {
            d.material.parameters.setVec4(k, packed[k]!);
          }
          if (exposureChanged) {
            d.misc.y = _exposure;
            d.material.parameters.setVec4('misc', d.misc);
          }
        }
      }
      lap(3);
    }
  }

  /// The object's bounding sphere this frame (Telltale frame): one sphere
  /// around its batches' mBoundingSpheres (ruling: REPORT-look-re "Still
  /// open" 3 — the exe's state +0x98/+0xa4 are presumably the mesh bound).
  void _bound(_Object o) {
    final centers = <Vector3>[];
    final radii = <double>[];
    for (final d in o.draws) {
      final c = d.tt.sphereCenter;
      final m = d.node.globalTransform.transform3(Vector3(c.x, c.y, -c.z));
      centers.add(Vector3(m.x, m.y, -m.z));
      radii.add(d.tt.sphereRadius);
    }
    if (centers.isEmpty) return;
    final mid =
        centers.fold(Vector3.zero(), (a, b) => a + b) /
        centers.length.toDouble();
    var r = 0.0;
    for (var i = 0; i < centers.length; i++) {
      r = math.max(r, (centers[i] - mid).length + radii[i]);
    }
    o.look
      ..center = mid
      ..radius = r;
  }
}
