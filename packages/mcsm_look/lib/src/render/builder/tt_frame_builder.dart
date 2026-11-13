import 'dart:typed_data';

import 'package:mcsm_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../../frame/frames.dart';
import '../../frame/glb_source.dart';
import '../../frame/look_frame.dart';
import '../../frame/scene_look.dart';
import '../../lighting/lighting.dart';
import '../../lighting/specular.dart';
import '../../materials/agent_look.dart';
import '../../materials/draw_constants.dart';
import '../../materials/materials.dart';
import '../../materials/pack.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import 'tt_camera.dart';

/// S1's frame on the renderer (the renderer merge's M2): built from the
/// frame source as S1's look draws it on flutter_scene, through S1's
/// programs (`S1/…`, cooked from its `.fmat` materials) and the same
/// constants (draw_constants.dart). So far the main pass's opaque,
/// unskinned meshes into the HDR scene target, then the display decode.
class TtFrameBuilder {
  TtFrameBuilder(this.slice, {this.width = 1280, this.height = 720});

  /// The slice directory (meshes and textures).
  final String slice;
  int width, height;

  final _glbs = <String, _Glb?>{};
  final _objects = <String, LookObject>{};

  /// The plan for [source]'s frame lit by [frame] (S1's look: its lights,
  /// agents and scene keys over the same runtime), or null without a camera.
  FramePlan? build(FrameSource source, LookFrame frame) {
    final cam = source.camera;
    if (cam == null) return null;
    frame.refresh();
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
    for (final a in source.agents) {
      if (!a.visible || a.meshes.isEmpty || a.bones != null) continue;
      _agentDraws(a, frame, exposure, plane, frameInfo, viewInfo, draws);
    }
    return FramePlan(
      {
        'hdr': TargetSpec(width, height, 'R16G16B16A16_FLOAT'),
        'depth': TargetSpec(width, height, 'D32_FLOAT_S8X24_UINT'),
        'backbuffer': TargetSpec(width, height, 'R8G8B8A8_UNORM'),
      },
      [
        RenderPassPlan(
          'main',
          [
            const Attachment('hdr', clear: [0, 0, 0, 1]),
          ],
          const Attachment('depth', clearDepth: 1, clearStencil: 0),
          draws,
        ),
        RenderPassPlan(
          'resolve',
          [
            const Attachment('backbuffer', clear: [0, 0, 0, 1]),
          ],
          null,
          [_resolve()],
        ),
      ],
    );
  }

  void _agentDraws(
    SceneAgent a,
    LookFrame frame,
    double exposure,
    Vector4 plane,
    Uint8List frameInfo,
    Uint8List viewInfo,
    List<DrawPlan> out,
  ) {
    final look = frame.agent(a.name);
    final model = TtCamera.mirrored(a.world);
    final object = _vec4s([
      for (var c = 0; c < 4; c++)
        Vector4(
          model.storage[c * 4],
          model.storage[c * 4 + 1],
          model.storage[c * 4 + 2],
          model.storage[c * 4 + 3],
        ),
      Vector4(1, 1, 1, 1),
    ]);
    // The draws, then their objects' bounds (one per light group and
    // family, as LookBinding groups them) and lighting.
    final sets = <(String, TtMaterial, int, LookObject, _Prim)>[];
    final bounds = <LookObject, (Vector3, double)>{};
    for (final stem in a.meshes) {
      final key = stem.toLowerCase();
      final glb = _glbs.containsKey(key)
          ? _glbs[key]
          : _glbs[key] = _Glb.read('$slice/meshes/$stem.glb');
      if (glb == null || glb.skinned) continue;
      for (final (k, prim) in glb.primitives.indexed) {
        final name = prim.material;
        final tt = name == null ? null : glb.materials[name];
        if (tt == null || name!.endsWith(' hull')) continue;
        final mode = ttDrawMode(tt, look);
        if (ttDrawBlend(tt, mode, look) != DrawBlend.opaque) continue;
        if (!look.textureVisible(tt.diffuseTexture)) continue;
        final group = look.groupFor(tt.diffuseTexture);
        final lightmapped = tt.family == Family.lightmapped;
        final o = _objects.putIfAbsent(
          '${a.name}|$group|$lightmapped',
          () => LookObject(a.name, group, lightmapped: lightmapped),
        );
        sets.add(('$stem#$k', tt, mode, o, prim));
        // Its bound (LookBinding._bound): the material's sphere through
        // the agent's world, merged per group.
        final s = tt.sphereCenter;
        final v = _transform(a.world, s);
        final (c, r) = bounds[o] ?? (Vector3.zero(), 0.0);
        bounds[o] = (c, mergeSphere(c, r, v, tt.sphereRadius));
      }
    }
    final lighting = <LookObject, Map<String, Vector4>>{};
    final solved = <LookObject, ObjectLighting>{};
    for (final MapEntry(key: o, value: (c, r)) in bounds.entries) {
      o
        ..center = c.clone()
        ..radius = r;
      final p = frame.probes == null || !frame.scene.lightEnvEnabled
          ? null
          : Vector3(a.position[0], a.position[1], a.position[2]);
      final l = solved[o] = frame.solve(o, lightEnvPoint: p);
      lighting[o] = packLighting(l);
    }
    for (final (mesh, tt, mode, o, prim) in sets) {
      final spec = ttSpec(tt, look);
      final specOn = specularOn(spec, solved[o]!);
      final params = {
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
          emissiveKey: look.emissiveIntensity(
            tt.emissive?.split(RegExp(r'[/\\]')).last,
          ),
        ),
      };
      out.add(
        DrawPlan(
          label: '${a.name}/$mesh',
          vertex: 'S1/TtMeshUnskinnedVertex.vert',
          pixel: 'S1/TtMesh.frag',
          geometry: DrawMeshGeometry(mesh, 0, 0, prim.indices),
          state: DrawState(
            cull: prim.doubleSided ? 'none' : 'back',
            frontCounterClockwise: true,
            depthFunc: 'less',
            blends: const [Blend()],
          ),
          viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
          vertexResources: StageResources(
            blocks: {
              'S1Object': object,
              'MaterialParams': _vec4s([for (final k in _params) params[k]!]),
              'FrameInfo': frameInfo,
            },
          ),
          pixelResources: StageResources(
            blocks: {
              'ViewInfo': viewInfo,
              'MaterialParams': _vec4s([for (final k in _params) params[k]!]),
            },
            textures: {
              'diffuse_map': _file(tt.diffuseFile, white: true),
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
              2: const SamplerState(
                minLinear: false,
                magLinear: false,
                mipLinear: false,
              ),
              3: const SamplerState(
                minLinear: false,
                magLinear: false,
                mipLinear: false,
              ),
              4: const SamplerState(),
            },
          ),
        ),
      );
    }
  }

  /// The scene target into the back buffer as S1's look resolves it:
  /// flutter_scene's resolve in its display mode (mcsm P16: the scene holds
  /// display-space colour; un-premultiplied, × exposure 1, clamped, written
  /// without the sRGB encode).
  DrawPlan _resolve() => DrawPlan(
    label: 'resolve',
    vertex: 'S1/FullscreenVertex.vert',
    pixel: 'S1/FlutterSceneResolve.frag',
    // flutter_scene's full-screen quad: two triangles of vec2 positions.
    geometry: InlineGeometry(_quad, 8, const {0: ('R32G32_FLOAT', 0)}, 6),
    state: const DrawState(
      cull: 'none',
      depthTest: false,
      depthWrite: false,
      blends: [Blend()],
    ),
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: StageResources(),
    pixelResources: StageResources(
      blocks: {'ResolveInfo': _resolveInfo},
      textures: {
        'scene_color': const TargetTexture('hdr'),
        'bloom_color': _black,
        // The auto exposure factor's red channel: 1 (no auto exposure).
        'exposure_factor': _white,
        'grading_lut': _black,
      },
      samplers: {
        for (var i = 0; i < 4; i++)
          i: const SamplerState(minLinear: false, magLinear: false),
      },
    ),
  );

  /// ResolveInfo: exposure 1, tone mapping display (5), everything else off.
  static final _resolveInfo =
      (Float32List(48)
            ..[0] = 1
            ..[1] = 5)
          .buffer
          .asUint8List();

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
typedef _Prim = ({String? material, int indices, bool doubleSided});

/// A mesh GLB as the builder reads it: its primitives in mesh then
/// primitive order (as tt_meshes.dart names them), the materials, and
/// whether it is skinned.
class _Glb {
  _Glb(this.primitives, this.materials, this.skinned);
  final List<_Prim> primitives;
  final Map<String, TtMaterial> materials;
  final bool skinned;

  static _Glb? read(String path) {
    final GlbSource g;
    try {
      g = GlbSource.read(path);
    } on Object {
      return null;
    }
    final mats = ((g.json['materials'] as List?) ?? const []).cast<Map>();
    final accessors = ((g.json['accessors'] as List?) ?? const []).cast<Map>();
    return _Glb(
      [
        for (final m in ((g.json['meshes'] as List?) ?? const []).cast<Map>())
          for (final p in (m['primitives'] as List).cast<Map>())
            (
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
