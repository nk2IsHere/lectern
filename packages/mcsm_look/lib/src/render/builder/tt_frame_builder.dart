import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_particles/mcsm_particles.dart' show ParticleCamera;
import 'package:vector_math/vector_math.dart';

import '../../frame/frames.dart';
import '../../frame/glb_source.dart';
import '../../frame/look_frame.dart';
import '../../frame/scene_look.dart';
import '../../lighting/light.dart';
import '../../lighting/lighting.dart';
import '../../lighting/specular.dart';
import '../../materials/agent_look.dart';
import '../../materials/draw_constants.dart';
import '../../materials/materials.dart';
import '../../materials/outline.dart';
import '../../materials/pack.dart';
import '../../post/anti_aliasing.dart';
import '../../post/depth_of_field.dart';
import '../../post/glow.dart';
import '../../post/post_color.dart';
import '../../post/rgba_png.dart';
import '../../shadows/gobo.dart';
import '../../shadows/occlusion_filter.dart';
import '../../shadows/shadows.dart';
import '../../text/text2_params.dart';
import '../../text/text_layout.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import '../texture_file.dart';
import 'tt_camera.dart';

part 'tt_kept.dart';
part 'tt_outline_plan.dart';
part 'tt_particle_plan.dart';
part 'tt_post_plan.dart';
part 'tt_shadow_plan.dart';
part 'tt_text_plan.dart';
part 'tt_textures.dart';
part 'tt_views.dart';

/// S1's frame on the renderer (the renderer merge): built from the frame
/// source as S1's look draws it on flutter_scene, through S1's programs
/// (`S1/…`, cooked from its `.fmat` materials) and the same constants
/// (draw_constants.dart): the shown 3D scene's shadows, main pass and
/// display chain, then each UI scene and other 3D scene drawn over it as
/// its own layer (tt_views.dart).
class TtFrameBuilder {
  TtFrameBuilder(this.slice, {this.width = 1280, this.height = 720});

  /// The slice directory (meshes and textures).
  final String slice;
  int width, height;

  /// The frame's final anti-aliasing where its scene takes it: null as the
  /// prefs pick it, else this one (comparisons against captures).
  FinalAntiAliasing? antiAliasing;

  final _glbs = <String, _Glb?>{};
  final _textFonts = <String, TextFont?>{};

  /// Whether the slice has a texture's PNG, by lower-case name.
  final _inSlice = <String, bool>{};

  /// Each texture's address modes (U, V, W) by lower-case stem.
  final _address = <String, List<String>>{};
  final _objects = <String, LookObject>{};

  /// Last frame's kept draws and their roles by place (tt_kept.dart).
  final _kept = <String, DrawPlan>{};
  final _keptRoles = <String, Map<String, FrameRole>>{};

  /// The frame's final anti-aliasing run so far (tt_views.dart).
  bool _aaOpen = true, _aaStarted = false;

  /// The plan for [source]'s frame lit by [frame] (S1's look: its lights,
  /// agents and scene keys over the same runtime) with [views] drawn over
  /// it in order; null when nothing draws (no camera and no view).
  FramePlan? build(
    FrameSource source,
    LookFrame frame, {
    List<TtView> views = const [],
  }) => _framePlan(source, frame, views);

  /// [source]'s scene lit by [frame] (S1's look: its lights, agents and
  /// scene keys over the same runtime) into [output]: its shadows, main
  /// pass and display chain; null without a camera, or for a [view] (a
  /// scene drawn over the frame, cleared transparent) that draws nothing.
  /// A [ui] scene takes the look's simple path: no glow and no depth of
  /// field.
  List<PassPlan>? _scenePasses(
    FrameSource source,
    LookFrame frame,
    Map<String, TargetSpec> targets, {
    required String output,
    String label = 'main',
    bool view = false,
    bool ui = false,
  }) {
    final cam = source.camera;
    if (cam == null) return null;
    frame.refresh();
    final aaRun = _aaStep(frame.scene);
    final agents = {for (final a in source.agents) a.name.toLowerCase(): a};
    // The lights take their agents' placement (LookBinding.update).
    for (final l in frame.lights) {
      final a = agents[l.name.toLowerCase()];
      if (a == null) continue;
      final q = Quaternion(
        a.rotation[0],
        a.rotation[1],
        a.rotation[2],
        a.rotation[3],
      );
      l
        ..position = Vector3(a.position[0], a.position[1], a.position[2])
        ..rotation = q
        ..direction = exeRotate(q, Vector3(0, 0, 1));
    }
    final camAgent = agents[cam.agent.toLowerCase()];
    final world = camAgent?.world ?? _compose(cam.position, cam.rotation);
    final camera = TtCamera(
      world,
      fovDegrees: cam.fovDegrees,
      near: cam.near,
      far: cam.far,
      width: width,
      height: height,
    );
    double readNum(String key, double d) =>
        switch (frame.valueOf(cam.agent, key)) {
          final num n => n.toDouble(),
          _ => d,
        };
    final exposure = libm.dpow(2, readNum('Exposure', 0));
    final plane = colorPlane(
      frame.scene,
      camera: CameraFxColor.read(frame.valueOf, cam.agent),
    );
    final frameInfo = _frameInfo(camera);
    final viewInfo = _vec4s([
      Vector4(camera.forward.x, camera.forward.y, camera.forward.z, 0),
    ]);
    final draws = <DrawPlan>[];
    final translucent = <(double, DrawPlan)>[];
    final shadowAgents = <_ShadowAgent>[];
    final glowSets = <_GlowSet>[];
    for (final a in source.agents) {
      if (!a.visible || a.meshes.isEmpty) continue;
      _agentDraws(
        a,
        frame,
        exposure,
        plane,
        frameInfo,
        viewInfo,
        camera,
        draws,
        translucent,
        shadowAgents,
        glowSets,
      );
    }
    // The 3D scene's texts among the blended draws (by their render layer).
    translucent.addAll(
      _textDraws(source, camera, frameInfo, viewInfo, exposure),
    );
    final particles = _particleDraws(
      source,
      camera,
      frameInfo,
      viewInfo,
      exposure,
    );
    if (view && draws.isEmpty && translucent.isEmpty && particles.isEmpty) {
      return null;
    }
    targets
      ..['hdr'] ??= TargetSpec(width, height, 'R16G16B16A16_FLOAT')
      ..['depth'] ??= TargetSpec(width, height, 'D32_FLOAT_S8X24_UINT')
      ..['scene_depth'] ??= TargetSpec(width, height, 'D32_FLOAT_S8X24_UINT')
      ..[output] ??= TargetSpec(width, height, 'R8G8B8A8_UNORM');
    final shadows = _shadowPasses(shadowAgents, frame, camera, targets);
    // The occlusion pass draws the opaque depth prepass (into `depth`, which
    // the main pass leaves for the glow mask).
    final prepass = shadows.any((p) => p.name == 'occlusion');
    return [
      ...shadows,
      RenderPassPlan(
        label,
        [
          // A view keeps what it leaves undrawn transparent: the frame
          // shows through (premultiplied, as the look's layers composite).
          Attachment(
            'hdr',
            clear: view ? const [0, 0, 0, 0] : const [0, 0, 0, 1],
          ),
        ],
        const Attachment('scene_depth', clearDepth: 1, clearStencil: 0),
        [
          ...draws,
          // Back to front by the look's sort key (Render Layer, then the
          // agent's view depth, then the set).
          for (final (_, d)
              in translucent..sort((a, b) => a.$1.compareTo(b.$1)))
            d,
          ...particles,
        ],
      ),
      ..._displayPasses(
        frame,
        glowSets,
        targets,
        camera,
        cam.agent,
        cam.far,
        source.prefs,
        output: output,
        ui: ui,
        aaRun: aaRun,
        prepass: prepass,
      ),
    ];
  }

  void _agentDraws(
    SceneAgent a,
    LookFrame frame,
    double exposure,
    Vector4 plane,
    Uint8List frameInfo,
    Uint8List viewInfo,
    TtCamera camera,
    List<DrawPlan> out,
    List<(double, DrawPlan)> translucent,
    List<_ShadowAgent> shadowAgents,
    List<_GlowSet> glowSets,
  ) {
    final look = frame.agent(a.name);
    final world = TtCamera.mirrored(a.world);
    final scale = renderScale(frame.valueOf, a.name);
    final plain = _objectBlock(
      scale.x == 1 && scale.y == 1 && scale.z == 1
          ? world
          : world * Matrix4.diagonal3(scale),
    );
    // The draws, then their objects' bounds (one per light group and
    // family, as LookBinding groups them) and lighting.
    final sets = <(String, TtMaterial, int, LookObject, _Prim)>[];
    // The outline hulls (mesh, hull material, primitive, its set's key) and
    // the sets by `<mesh>|<material>`.
    final hulls = <(String, TtMaterial, _Prim, String)>[];
    final setIndex = <String, int>{};
    final bounds = <LookObject, (Vector3, double)>{};
    final skinnedObjects = <LookObject>{};
    // A skinned agent's meshes are its rig's (the manifest's outputs.rig:
    // one glTF mesh per Telltale mesh, with the rig's skin).
    final rig = switch (frame.entry(a.name)?.json['outputs']) {
      {'rig': final String r} when a.bones != null => r,
      _ => null,
    };
    // The meshes shown: each one's `Mesh <stem> - Visible` key when set
    // (S1's Mouth.lua swaps the mouths with them; chores hide a head), else
    // as the scene loads it (the manifest's visible flag: a rig's other
    // mouths and helmets start hidden), as the look's binding applies them.
    final loaded = {
      for (final m
          in ((frame.entry(a.name)?.json['meshes'] as List?) ?? const [])
              .cast<Map>())
        if (m['mesh'] case final String file)
          file.toLowerCase().replaceFirst(RegExp(r'\.d3dmesh$'), ''):
              m['visible'] != false,
    };
    bool shown(String stem) => switch (a.keys('Mesh $stem - Visible')) {
      final bool v => v,
      _ => loaded[stem.toLowerCase()] ?? true,
    };
    final wanted = {
      for (final m in a.meshes)
        if (shown(m)) m.toLowerCase(),
    };
    // The agent's mesh bounds by D3DMesh name and its rig's inverse binds
    // (the shadow casters' boxes).
    final meshBounds = <String, MeshBounds>{};
    Map<String, Matrix4>? binds;
    for (final stem in rig == null ? a.meshes : [rig]) {
      final file = rig == null ? 'meshes/$stem.glb' : stem;
      final mesh = file.substring(0, file.length - 4);
      final key = mesh.toLowerCase();
      final glb = _glbs.containsKey(key)
          ? _glbs[key]
          : _glbs[key] = _Glb.read('$slice/$file');
      if (glb == null || glb.skinned != (rig != null)) continue;
      meshBounds.addAll(glb.bounds);
      if (rig != null) binds = glb.binds;
      if (rig == null && !wanted.contains(stem.toLowerCase())) continue;
      for (final (k, prim) in glb.primitives.indexed) {
        if (rig != null && !wanted.contains(prim.mesh)) continue;
        final name = prim.material;
        final tt = name == null ? null : glb.materials[name];
        if (tt == null) continue;
        // An outline hull draws after its set ([_hullDraw]).
        if (tt.outlineHull || name!.endsWith(' hull')) {
          hulls.add((
            rig == null ? '$stem#$k' : '$mesh#$k',
            tt,
            prim,
            '${rig == null ? stem : prim.mesh}|${name!.substring(0, name.length - 5)}',
          ));
          continue;
        }
        setIndex['${rig == null ? stem : prim.mesh}|$name'] = sets.length;
        final mode = ttDrawMode(tt, look);
        if (!look.textureVisible(tt.diffuseTexture)) continue;
        // A Shader* call hides the set (its texture by either name).
        if (a.textures case final sw?
            when _TtTextures._textureNames(tt).any(sw.hidden)) {
          continue;
        }
        final group = look.groupFor(tt.diffuseTexture);
        final lightmapped = tt.family == Family.lightmapped;
        final o = _objects.putIfAbsent(
          '${a.name}|$group|$lightmapped',
          () => LookObject(a.name, group, lightmapped: lightmapped),
        );
        sets.add((rig == null ? '$stem#$k' : '$mesh#$k', tt, mode, o, prim));
        // Its bound (LookBinding._bound): the material's sphere through
        // the agent's world, merged per group.
        final s = tt.sphereCenter;
        final v = _transform(a.world, s);
        final (c, r) = bounds[o] ?? (Vector3.zero(), 0.0);
        bounds[o] = (c, mergeSphere(c, r, v, tt.sphereRadius));
        if (rig != null) skinnedObjects.add(o);
      }
    }
    final lighting = <LookObject, Map<String, Vector4>>{};
    Vector3? lightEnvPoint;
    final solved = <LookObject, ObjectLighting>{};
    for (final MapEntry(key: o, value: (c, r)) in bounds.entries) {
      // 1.1f for a render object with a skinned mesh (LookBinding._bound,
      // formats/telltale/visual/shading.md "The 1.1 radius factor").
      o
        ..center = c.clone()
        ..radius = skinnedObjects.contains(o) ? _f32(_f32(r) * _f32(1.1)) : r;
      // The LightEnv point, only where the solve samples the probes: the
      // agent's `Render LightEnv Node` joint (default the head), else its
      // root, as the look reads it (LookBinding's lightEnvNode).
      final p =
          frame.probes == null || !frame.scene.lightEnvEnabled || !look.lightEnv
          ? null
          : lightEnvPoint ??= _lightEnvPoint(a, look, scale);
      final l = solved[o] = frame.solve(o, lightEnvPoint: p);
      lighting[o] = packLighting(l);
    }
    // The agent's view depth for the alpha sort: its bounds' centre (the
    // look's agent mid point), along the camera's forward, over 0–200.
    final mid = bounds.values.isEmpty
        ? Vector3(a.position[0], a.position[1], a.position[2])
        : bounds.values.first.$1;
    final depth = (Vector3(mid.x, mid.y, -mid.z) - camera.position)
        .dot(camera.forward)
        .clamp(0.0, 200.0);
    final q = ((1 - depth * 0.005) * 4095).floor();
    final caster = _ShadowAgent(
      look,
      _casterCorners(a, scale, [
        for (final m
            in ((frame.entry(a.name)?.json['meshes'] as List?) ?? const [])
                .cast<Map>())
          if (m['mesh'] case final String name) ?meshBounds[name],
      ], binds),
      {for (final (_, tt, _, _, _) in sets) look.groupFor(tt.diffuseTexture)},
    );
    // A draw's vertex stage: S1Object (a palette set's own placement) or
    // the skinned stage's joints, with the draw's block.
    StageResources vertexOf(_Prim prim, TtMaterial tt, Uint8List params) =>
        switch (prim.palette) {
          null => StageResources(
            blocks: {
              'S1Object': switch (tt.localTransform) {
                final lt? => _objectBlock(
                  _paletteSet(lt, world, scale, a.name, frame, camera),
                ),
                null => plain,
              },
              'MaterialParams': params,
              'FrameInfo': frameInfo,
            },
          ),
          final palette => _skinnedResources(
            a,
            palette,
            prim.inverseBinds,
            camera,
            params,
          ),
        };
    final setPlans = <DrawPlan>[];
    // The alpha sort key of set [sub]: Render Layer, then the agent's view
    // depth, then the set.
    double orderOf(int sub) =>
        look.renderLayer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
    for (final (sub, (mesh, tt, mode, o, prim)) in sets.indexed) {
      final kind = ttDrawBlend(tt, mode, look);
      final skinned = prim.palette != null;
      final (vs, ps) = _programs(kind, look.blendDepthWrite, skinned);
      final spec = ttSpec(tt, look);
      final specOn = specularOn(spec, solved[o]!);
      final emissiveKey = look.emissiveIntensity(
        tt.emissive?.split(RegExp(r'[/\\]')).last,
      );
      final values = {
        ..._defaults,
        ...lighting[o]!,
        ...ttDrawConstants(
          tt,
          look,
          frame.scene,
          exposure,
          spec,
          specOn,
          plane,
          mode: mode,
          instance: look.textureInstance(tt.diffuseTexture),
          emissiveKey: emissiveKey,
        ),
      };
      // One MaterialParams buffer for both stages (the shadows write theirs).
      final params = Float32List(_params.length * 4);
      for (final (i, k) in _params.indexed) {
        params.setAll(i * 4, values[k]!.storage);
      }
      final paramBytes = params.buffer.asUint8List();
      final plan = (
        DrawPlan(
          label: '${a.name}/$mesh',
          vertex: vs,
          pixel: ps,
          geometry: DrawMeshGeometry(mesh, 0, 0, prim.indices),
          state: DrawState(
            cull: prim.doubleSided ? 'none' : 'back',
            frontCounterClockwise: true,
            depthTest: look.renderDepthTest,
            depthWrite:
                kind == DrawBlend.opaque ||
                (kind == DrawBlend.blend && look.blendDepthWrite),
            depthFunc: 'lessEqual',
            blends: [_blend(kind)],
          ),
          viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
          vertexResources: vertexOf(prim, tt, paramBytes),
          pixelResources: StageResources(
            blocks: {'ViewInfo': viewInfo, 'MaterialParams': paramBytes},
            textures: {
              'diffuse_map': _diffuseOf(a, look, tt),
              'light_map': _file(tt.lightmap),
              'emissive_map': _file(tt.emissive),
              'aux_map': _file(tt.environment ?? tt.normalMap ?? tt.detail),
              'tt_occlusion': _black,
            },
            samplers: {
              0: SamplerState(
                minLinear: false,
                magLinear: false,
                mipLinear: false,
                address: [
                  tt.diffuseClampU ? 'clamp' : 'wrap',
                  tt.diffuseClampV ? 'clamp' : 'wrap',
                  'wrap',
                ],
              ),
              1: const SamplerState(
                mipLinear: false,
                address: ['clamp', 'clamp', 'clamp'],
              ),
              2: _pointSampler(tt.emissive),
              3: _pointSampler(tt.environment ?? tt.normalMap ?? tt.detail),
              4: const SamplerState(),
            },
          ),
        ),
      );
      glowSets.add(
        _TtPostPlan.glowSet(
          plan.$1,
          tt,
          look,
          mode,
          kind == DrawBlend.opaque,
          prim.doubleSided,
          emissiveKey,
        ),
      );
      if (kind == DrawBlend.opaque) {
        out.add(plan.$1);
        caster.sets.add(
          _ShadowSet(
            look,
            tt,
            look.groupFor(tt.diffuseTexture),
            prim.doubleSided,
            plan.$1,
            params,
          ),
        );
      } else {
        translucent.add((orderOf(sub), plan.$1));
      }
      setPlans.add(plan.$1);
    }
    for (final (mesh, tt, prim, key) in hulls) {
      if (!outlineDrawn(
        tt.flags,
        colorWrite: look.renderColorWrite,
        toonOutline: look.toonOutline,
      )) {
        continue;
      }
      final si = setIndex[key];
      final readsAlpha =
          modeAlphaTests(tt.alphaMode) || modeHasVarAlpha(tt.alphaMode);
      final (d, params) = _hullDraw(
        label: '${a.name}/$mesh',
        mesh: mesh,
        tt: tt,
        look: look,
        prim: prim,
        vertex: (p) => vertexOf(prim, tt, p),
        set: readsAlpha && si != null ? setPlans[si] : null,
        frame: frame,
        exposure: exposure,
        plane: plane,
        camera: camera,
      );
      if (tt.blend) {
        // Under its set: in Main_Alpha the hulls draw before their sets.
        translucent.add((orderOf(si ?? 0) - 1e-9, d));
        continue;
      }
      out.add(d);
      // Its receivers' shadow like the mesh's; the glow mask's depth.
      caster.sets.add(
        _ShadowSet(
          look,
          tt,
          look.groupFor(tt.diffuseTexture),
          prim.doubleSided,
          d,
          params,
          shadowAt: _outlineParams.indexOf('shadow'),
          occlusionSampler: 1,
          hull: true,
        ),
      );
      glowSets.add(_GlowSet(d, true, prim.doubleSided, 0, null));
    }
    if (caster.sets.isNotEmpty) shadowAgents.add(caster);
  }

  /// The TtMesh programs for a draw of [kind]: opaque, alpha blend (with
  /// the agent's depth write on its alpha path), or add, as the look picks
  /// the `.fmat` (ttMeshMaterialAsset).
  static (String, String) _programs(
    DrawBlend kind,
    bool depthWrite,
    bool skinned,
  ) {
    final name = switch (kind) {
      DrawBlend.opaque => 'TtMesh',
      DrawBlend.add => 'TtMeshAdd',
      _ when depthWrite && kind == DrawBlend.blend => 'TtMeshBlendDepth',
      _ => 'TtMeshBlend',
    };
    return (
      'S1/$name${skinned ? 'Skinned' : 'Unskinned'}Vertex.vert',
      'S1/$name.frag',
    );
  }

  /// The colour blend of a draw of [kind]: none when opaque; flutter_scene's
  /// premultiplied "over" (mcsm P26) for alpha blend and add (whose shader
  /// zeroes alpha); the material's own for the multiplies and subtract
  /// (look_scene's ttBlendEquation).
  static Blend _blend(DrawBlend kind) => switch (kind) {
    DrawBlend.opaque => const Blend(),
    DrawBlend.multiply => const Blend(
      enabled: true,
      color: ['dstColor', 'zero', 'add'],
      alpha: ['zero', 'one', 'add'],
    ),
    DrawBlend.invMultiply => const Blend(
      enabled: true,
      color: ['zero', 'invSrcColor', 'add'],
      alpha: ['zero', 'one', 'add'],
    ),
    DrawBlend.subtract => const Blend(
      enabled: true,
      color: ['one', 'one', 'revSubtract'],
      alpha: ['zero', 'one', 'add'],
    ),
    _ => const Blend(
      enabled: true,
      color: ['one', 'invSrcAlpha', 'add'],
      alpha: ['one', 'invSrcAlpha', 'add'],
    ),
  };

  /// A skinned draw's vertex stage (flutter_scene's skinned body): its
  /// FrameInfo (an identity model matrix: the joints carry the placement),
  /// and the joint texture, 4 RGBA32F texels a joint in a square, each
  /// joint the agent's world × its posed joint (root space) × the rig's
  /// inverse bind, mirrored into flutter_scene's frame: the look's joint
  /// nodes' `globalTransform × inverseBind`.
  StageResources _skinnedResources(
    SceneAgent a,
    List<String> palette,
    List<Matrix4>? inverseBinds,
    TtCamera camera,
    Uint8List materialParams,
  ) {
    final rows = a.joints?.call(palette);
    // A power of two, as flutter_scene's skin sizes it: a joint's four
    // texels then never straddle a row (the stage reads them along one).
    var side = 4;
    while (side * side < palette.length * 4) {
      side *= 2;
    }
    final texels = Float32List(side * side * 4);
    final w = Matrix4.fromFloat32List(a.world);
    for (var k = 0; k < palette.length; k++) {
      final posed = Matrix4.identity();
      if (rows != null) {
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            posed.setEntry(r, c, rows[k * 12 + r * 4 + c]);
          }
        }
      }
      final bind = inverseBinds != null && k < inverseBinds.length
          ? inverseBinds[k]
          : Matrix4.identity();
      final joint = w * posed * bind as Matrix4;
      texels.setAll(
        k * 16,
        TtCamera.mirrored(Float32List.fromList(joint.storage)).storage,
      );
    }
    final info = Float32List(44)
      ..setAll(0, Matrix4.identity().storage)
      ..setAll(16, camera.transform.storage)
      ..[32] = camera.position.x
      ..[33] = camera.position.y
      ..[34] = camera.position.z
      ..[35] = 1
      ..[36] = side.toDouble();
    return StageResources(
      blocks: {
        'FrameInfo': info.buffer.asUint8List(),
        'MaterialParams': materialParams,
      },
      textures: {
        'joints_texture': ConstantTexture(
          'R32G32B32A32_FLOAT',
          texels.buffer.asUint8List(),
          width: side,
          height: side,
        ),
      },
      samplers: {
        0: const SamplerState(
          minLinear: false,
          magLinear: false,
          mipLinear: false,
        ),
      },
    );
  }

  static double _f32(double x) => (Float32List(1)..[0] = x)[0];

  /// [a]'s LightEnv point (Telltale frame): its posed `Render LightEnv
  /// Node` joint through its world and render scale; a skeleton without it
  /// (or none) gives the root.
  static Vector3 _lightEnvPoint(SceneAgent a, AgentLook look, Vector3 scale) {
    final w = Matrix4.fromFloat32List(a.world)..scaleByVector3(scale);
    final rows = a.joints?.call([look.lightEnvNode]);
    final j = rows == null || rows.length < 12
        ? Vector3.zero()
        : Vector3(rows[3], rows[7], rows[11]);
    return w.transformed3(j);
  }

  /// A palette set's world matrix (flutter_scene's frame), as the look
  /// places it each frame (LookBinding._placePaletteSets,
  /// formats/telltale/visual/meshes.md "How the exe draws a
  /// local-transform palette set"): type 0 faces the camera at
  /// p + g·R·t (p, R the agent's world position and rotation, g its Render
  /// Global Scale, t the entry's translation), scaled by the agent's render
  /// scale; other types take the entry's transform under the agent's world.
  static Matrix4 _paletteSet(
    LocalTransformEntry entry,
    Matrix4 world,
    Vector3 scale,
    String agent,
    LookFrame frame,
    TtCamera camera,
  ) {
    final p = world.getTranslation();
    final r = world.getRotation();
    for (var i = 0; i < 3; i++) {
      final c = r.getColumn(i);
      final l = c.length;
      if (l > 0) r.setColumn(i, c / l);
    }
    final g = switch (frame.valueOf(agent, 'Render Global Scale')) {
      final num v => v.toDouble(),
      _ => 1.0,
    };
    final t = entry.translation;
    if (entry.cameraFacing == 0) {
      final f = camera.forward.clone();
      final right = camera.up.cross(-f)..normalize();
      final up = (-f).cross(right);
      final at = p + r.transformed(Vector3(t.x, t.y, -t.z) * g);
      return Matrix4.identity()
        ..setTranslation(at)
        ..setRotation(Matrix3.columns(-right, up, f))
        ..scaleByVector3(scale);
    }
    final q = entry.rotation;
    final local = Matrix4.compose(
      Vector3(t.x, t.y, -t.z),
      Quaternion(-q.x, -q.y, q.z, q.w),
      Vector3.all(1),
    );
    return world.clone()
      ..scaleByVector3(scale)
      ..multiply(local);
  }

  /// S1Object: the model matrix's columns and the instance colour (white).
  static Uint8List _objectBlock(Matrix4 m) => _vec4s([
    for (var c = 0; c < 4; c++)
      Vector4(
        m.storage[c * 4],
        m.storage[c * 4 + 1],
        m.storage[c * 4 + 2],
        m.storage[c * 4 + 3],
      ),
    Vector4(1, 1, 1, 1),
  ]);

  /// The scene target into the back buffer as S1's look resolves it:
  /// flutter_scene's resolve in its display mode (mcsm P16: the scene holds
  /// display-space colour; un-premultiplied, × exposure 1, clamped, written
  /// without the sRGB encode).
  static final _quad = Float32List.fromList([
    -1, -1, 1, -1, -1, 1, //
    -1, 1, 1, -1, 1, 1, //
  ]).buffer.asUint8List();

  // The material's default_black and default_white hints: 1 × 1 texels.
  static final _black = ConstantTexture(
    'R8G8B8A8_UNORM',
    Uint8List.fromList([0, 0, 0, 0]),
  );
  static final _white = ConstantTexture(
    'R8G8B8A8_UNORM',
    Uint8List.fromList([255, 255, 255, 255]),
  );

  static TextureRef _file(String? path, {bool white = false}) {
    if (path == null) return white ? _white : _black;
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return FileTexture(dot < 0 ? name : name.substring(0, dot));
  }

  static Uint8List _frameInfo(TtCamera c) {
    final b = Float32List(28);
    b.setAll(0, c.transform.storage);
    b[16] = c.position.x;
    b[17] = c.position.y;
    b[18] = c.position.z;
    return b.buffer.asUint8List();
  }

  static Uint8List _vec4s(List<Vector4> vs) {
    final b = Float32List(vs.length * 4);
    for (final (i, v) in vs.indexed) {
      b.setAll(i * 4, v.storage);
    }
    return b.buffer.asUint8List();
  }

  static Vector3 _transform(Float32List w, Vector3 s) => Vector3(
    w[0] * s.x + w[4] * s.y + w[8] * s.z + w[12],
    w[1] * s.x + w[5] * s.y + w[9] * s.z + w[13],
    w[2] * s.x + w[6] * s.y + w[10] * s.z + w[14],
  );

  static Float32List _compose(List<double> p, List<double> q) =>
      Float32List.fromList(
        Matrix4.compose(
          Vector3(p[0], p[1], p[2]),
          Quaternion(q[0], q[1], q[2], q[3]),
          Vector3.all(1),
        ).storage,
      );
}

/// One glTF primitive as the builder draws it: its material's name, its
/// index count and whether its material is double-sided.
typedef _Prim = ({
  String? material,
  int indices,
  bool doubleSided,
  String mesh,
  List<String>? palette,
  List<Matrix4>? inverseBinds,
});

/// A mesh GLB as the builder reads it: its primitives in mesh then
/// primitive order (as tt_meshes.dart names them), the materials, and
/// whether it is skinned.
class _Glb {
  _Glb(this.primitives, this.materials, this.skinned, this.bounds, this.binds);
  final List<_Prim> primitives;
  final Map<String, TtMaterial> materials;
  final bool skinned;

  /// Each mesh's stored bounds by D3DMesh name, and the skins' inverse
  /// binds by joint (the last skin's for a joint in several).
  final Map<String, MeshBounds> bounds;
  final Map<String, Matrix4> binds;

  static _Glb? read(String path) {
    final GlbSource g;
    try {
      g = GlbSource.read(path);
    } on Object {
      return null;
    }
    final mats = ((g.json['materials'] as List?) ?? const []).cast<Map>();
    final accessors = ((g.json['accessors'] as List?) ?? const []).cast<Map>();
    final nodes = ((g.json['nodes'] as List?) ?? const []).cast<Map>();
    final skins = ((g.json['skins'] as List?) ?? const []).cast<Map>();
    // Each mesh's skin palette: its node's skin's joints by name (16 hex
    // digits, the skeleton's Symbols).
    // And its inverse bind matrices (glTF's column-major MAT4s, the
    // Telltale frame), from the binary chunk.
    final accessorsAll = accessors;
    final views = ((g.json['bufferViews'] as List?) ?? const []).cast<Map>();
    List<Matrix4> binds(int accessor) {
      final acc = accessorsAll[accessor];
      final view = views[acc['bufferView'] as int];
      final bin = 20 + g.jsonLength + 8;
      final at =
          bin +
          ((view['byteOffset'] as int?) ?? 0) +
          ((acc['byteOffset'] as int?) ?? 0);
      final f = ByteData.sublistView(g.bytes);
      return [
        for (var k = 0; k < (acc['count'] as int); k++)
          Matrix4.fromList([
            for (var i = 0; i < 16; i++)
              f.getFloat32(at + (k * 16 + i) * 4, Endian.little),
          ]),
      ];
    }

    final bindsBySkin = <int, List<Matrix4>>{};
    final meshBinds = <int, List<Matrix4>>{
      for (final n in nodes)
        if (n['mesh'] case final int m)
          if (n['skin'] case final int sk)
            if (skins[sk]['inverseBindMatrices'] case final int a)
              m: bindsBySkin[sk] ??= binds(a),
    };
    final palettes = <int, List<String>>{
      for (final n in nodes)
        if (n['mesh'] case final int m)
          if (n['skin'] case final int sk)
            m: [
              for (final j in (skins[sk]['joints'] as List).cast<int>())
                nodes[j]['name'] as String,
            ],
    };
    final meshes = ((g.json['meshes'] as List?) ?? const []).cast<Map>();
    return _Glb(
      [
        for (final (mi, m) in meshes.indexed)
          for (final p in (m['primitives'] as List).cast<Map>())
            (
              mesh: (m['name'] as String? ?? '').toLowerCase().replaceFirst(
                RegExp(r'\.d3dmesh$'),
                '',
              ),
              palette: palettes[mi],
              inverseBinds: meshBinds[mi],
              material: switch (p['material']) {
                final int i => mats[i]['name'] as String?,
                _ => null,
              },
              indices: accessors[p['indices'] as int]['count'] as int,
              doubleSided: switch (p['material']) {
                final int i => mats[i]['doubleSided'] == true,
                _ => false,
              },
            ),
      ],
      TtMaterial.fromGlb(g),
      ((g.json['skins'] as List?) ?? const []).isNotEmpty,
      MeshBounds.fromGlb(g),
      {
        for (final (sk, skin) in skins.indexed)
          if (skin['inverseBindMatrices'] case final int a)
            for (final (i, j) in (skin['joints'] as List).cast<int>().indexed)
              nodes[j]['name'] as String: (bindsBySkin[sk] ??= binds(a))[i],
      },
    );
  }
}

/// The TtMesh MaterialParams block's members in the material's order
/// (tt_mesh.fmat), and the defaults of those no constant writes.
const _params = [
  'mode', 'lm', 'misc', 'diffuse_color', 'ambient_color', 'fog_color', //
  'fog_params', 'uv_xform', 'sh0', 'sh1', 'sh2', 'sh3', 'sh4', 'sh5', 'sh6',
  'sh7', 'sh8', 'sh_min', 'cc_params', 'color_plane', 'light_px', 'light_py',
  'light_pz', 'light_r', 'light_g', 'light_b', 'light_cc', 'light_min',
  'light_inv', 'light_wa', 'light_wb', 'light_sr', 'light_sg', 'light_sb',
  'spec', 'spec_color', 'aux', 'detail_xform', 'detail_move', 'uv_rot',
  'shadow', 'shadow_light', 'shadow_screen', 'shadow_color',
];
final _defaults = {
  for (final k in _params) k: Vector4.zero(),
  'lm': Vector4(1, 0.5, 1, 0),
  'misc': Vector4(1, 1, 0, 0),
  'diffuse_color': Vector4(1, 1, 1, 1),
  'fog_params': Vector4(0, 1, 0, 0),
  'uv_xform': Vector4(1, 1, 0, 0),
  'light_wa': Vector4(1, 1, 1, 1),
  'spec': Vector4(1, 0, 0, 0),
  'detail_xform': Vector4(1, 0, 0, 1),
  'uv_rot': Vector4(1, 0, 0, 1),
  'shadow_light': Vector4(0, 1, 0, 1),
  'shadow_screen': Vector4(0.015625, 0.027778, 1024, 0),
};
