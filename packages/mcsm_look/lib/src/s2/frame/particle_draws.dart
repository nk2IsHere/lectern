import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_particles/mcsm_particles.dart';
import 'package:vector_math/vector_math.dart';

import '../constant_block.dart';
import '../frame_plan.dart';
import '../light_env.dart';
import '../program_choice.dart';
import 'frame_builder.dart';
import 'mesh_draws.dart';
import 'mesh_resources.dart';
import 'particle_state.dart';

/// A particle bucket's draw in the main pass and its key in the blended
/// list (below the kind): Render Layer plus Layer Bias, and the depth
/// field fixed at 0x3ff, so a bucket draws after the blended meshes of its
/// layer (formats/s2/particles.md "Where particles draw").
typedef S2ParticleDraw = (int, S2DrawPlan);

/// The frame's particle draws, one per bucket with particles in view, in
/// the order the buckets were made.
List<S2ParticleDraw> s2ParticleDraws(S2Frame f) {
  final ps = f.memory.particles;
  if (ps == null || ps.buckets.isEmpty) return const [];
  final planes = s2FrustumPlanes(Float32List.sublistView(f.camera, 0, 64));
  final out = <S2ParticleDraw>[];
  for (final b in ps.buckets.values) {
    if (b.particles.isEmpty || b.emitters.isEmpty) continue;
    final d = _draw(f, ps, b, planes);
    if (d != null) out.add(d);
  }
  return out;
}

S2ParticleDraw? _draw(
  S2Frame f,
  S2Particles ps,
  S2Bucket b,
  List<double> planes,
) {
  final e = b.emitters.first, k = e.keys;
  final box = b.box();
  if (box == null) return null;
  final world = b.localSpace ? e.world : Matrix4.identity();
  if (!s2BoxInView(box, world.storage, planes)) return null;
  // The camera in the bucket's space.
  final cam = f.cameraState;
  final q = Quaternion(
    cam.rotation[0],
    cam.rotation[1],
    cam.rotation[2],
    cam.rotation[3],
  );
  var pos = Vector3(cam.position[0], cam.position[1], cam.position[2]);
  // The camera looks along its local +Z (camera_buffer.dart).
  var fwd = s2Rotate(q, Vector3(0, 0, 1));
  if (b.localSpace) {
    final inv = Matrix4.inverted(world);
    pos = inv.transformed3(pos);
    fwd = inv.rotated3(fwd);
  }
  final facing = k.geometry == 3 || k.geometry == 5 || k.faceDirection;
  final lit = k.lighting && k.envLightGroup != -2;
  final layout = S2ParticleLayout(
    facing: facing,
    rotation3d: k.rotation3d,
    lighting: k.lighting,
  );
  final runs = e.sprite?.animations ?? const <SpriteAnimation>[];
  final (bytes, count) = s2FillBucket(
    b,
    layout,
    S2FillView(pos, fwd),
    run: (p) => p.frameIndex < runs.length
        ? (runs[p.frameIndex].start, runs[p.frameIndex].count)
        : (0, 1),
  );
  if (count == 0) return null;
  final file = k.properties == null ? null : ps.file(k.properties!);
  final mode = k.alphaMode == -1 ? (e.sprite?.blendMode ?? 1) : k.alphaMode;
  final alphaTest = const {2, 3, 4, 11, 12, 13, 14}.contains(mode);
  final features = [
    'PARTICLE_VERTEX_TEXTURE',
    if (k.geometry == 3 || k.geometry == 5)
      'PARTICLE_FACING_3D'
    else if (k.rotation3d) ...[
      'PARTICLE_ROTATION_3D',
      if ((file?.maps.length ?? 0) > 3) 'PARTICLE_ROTATION_3D_TEXTURE',
    ] else if (k.faceDirection)
      'PARTICLE_FACING',
    if (k.smooth) 'PARTICLE_SMOOTH_ANIMATION',
    if (k.softDepth || k.lowResolution) 'SOFT_DEPTH_TEST',
    if (k.geometry == 4 || k.geometry == 5) 'PARTICLE_TEXCOORD',
    if (lit) 'ENV_LIGHTING',
    if (alphaTest) 'ALPHA_TEST',
  ];
  final prog = f.context.programOrNull('Particle', features);
  if (prog == null) return null;
  final pass = prog.passes.first;
  final vs = f.index.shaders[pass.vertex!]!;
  final attrs = layout.attributes;
  final registers = <int, (String, int)>{
    for (final a in vs.attributes) a.register: ?attrs[(a.semantic, a.index)],
  };
  final blocks = _blocks(f, k, e, lit, b.localSpace);
  final textures = _textures(f, ps, k, e, file, prog.samplers);
  S2Resources res(String? id) {
    final r = S2Resources();
    final s = id == null ? null : f.index.shaders[id];
    if (s == null) return r;
    for (final blk in s.blocks) {
      if (blocks[blk.name] case final bytes?) {
        r.blocks[blk.name] = bytes;
      } else {
        f.context.warnings.add('particles $id: no ${blk.name}');
      }
    }
    for (final (name, slot) in s2TextureBindings(s)) {
      final t = textures[name];
      if (t == null) {
        f.context.warnings.add('particles $id: no texture $name');
        continue;
      }
      r.textures[name] = t.$1;
      if (slot != null && t.$2 != null) r.samplers[slot] = t.$2!;
    }
    return r;
  }

  final layer = (k.renderLayer + k.layerBias).clamp(-0x8000, 0x7fff) + 0x8000;
  final plan = S2DrawPlan(
    label: 'particles ${b.key} ($count)',
    vertex: pass.vertex!,
    pixel: pass.pixel,
    geometry: S2InlineGeometry(
      bytes,
      layout.stride,
      registers,
      count * 6,
      indices: _indices(count),
    ),
    state: _state(mode, k.depthTest, alphaTest),
    viewport: [
      0,
      0,
      f.context.width.toDouble(),
      f.context.height.toDouble(),
      0,
      1,
    ],
    vertexResources: res(pass.vertex),
    pixelResources: res(pass.pixel),
  );
  return ((layer << 10 | 0x3ff) << 10, plan);
}

/// The shared quad indices, grown as a draw needs (one object per size
/// the runner keeps).
Uint8List _indices(int count) {
  if (count > _quadCount) {
    _quadCount = math.max(count, _quadCount * 2);
    _quads = s2QuadIndices(_quadCount);
  }
  return Uint8List.sublistView(_quads, 0, count * 12);
}

int _quadCount = 0;
Uint8List _quads = Uint8List(0);

/// The bucket's state: no culling, depth tested greater-equal (reversed)
/// without writing, target 0 blended by its mode with alpha zeroed (the
/// alpha-test modes unblended), the glow target masked off. [ORACLE2 ep201
/// Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s, tag pt-mine, eid 3201;
/// recap tags shplaza, disclaimer; BeaconTown tag walk2-struggle]
S2DrawState _state(int mode, bool depthTest, bool alphaTest) => S2DrawState(
  cull: 'none',
  frontCounterClockwise: true,
  depthTest: depthTest,
  depthWrite: false,
  depthFunc: 'greaterEqual',
  blends: [
    S2Blend(
      enabled: !alphaTest,
      color: alphaTest ? const ['zero', 'zero', 'add'] : s2BlendFactors(mode),
      alpha: const ['zero', 'zero', 'add'],
    ),
    const S2Blend(
      color: ['zero', 'zero', 'add'],
      alpha: ['zero', 'zero', 'add'],
      writeMask: 0,
    ),
  ],
);

Map<String, Uint8List> _blocks(
  S2Frame f,
  S2EmitterKeys k,
  S2Emitter e,
  bool lit,
  bool local,
) {
  final m = f.index.members;
  final particle = S2ConstantBlock(m[10]!)
    ..set('sTextureSheetParams', [
      (e.sprite?.columns ?? 1).toDouble(),
      (e.sprite?.rows ?? 1).toDouble(),
    ])
    ..set('sParticlePivotParams', [k.pivotX, k.pivotY])
    ..set('sParticleLinearDepthAlphaScaleBias', [
      k.linearDepthAlphaScale,
      k.linearDepthAlphaBias,
    ]);
  final object = S2ConstantBlock(m[3]!);
  final w = local ? e.world.storage : Matrix4.identity().storage;
  final rows = [
    for (var r = 0; r < 3; r++)
      for (var c = 0; c < 4; c++) w[c * 4 + r],
  ];
  for (var r = 0; r < 3; r++) {
    final row = rows.sublist(r * 4, r * 4 + 4);
    object
      ..set('sWorldMatrix', row, element: r)
      ..set('sPrevWorldMatrix', row, element: r);
  }
  final instance = S2ConstantBlock(m[4]!)
    ..set('sLightmapTransform', [0, 0, 1, 1])
    ..put('sAlphaRef', k.alphaRef);
  return {
    'BufferCamera': f.camera,
    'BufferScene': f.scene,
    'BufferObject': object.bytes,
    'BufferParticle': particle.bytes,
    'BufferInstance': instance.bytes,
    if (lit)
      ...s2DrawLightBlocks(f, k.envLightGroup.clamp(0, 19), 2)
    else
      'BufferLightEnv': _unlitLightEnv(f),
  };
}

/// The light environment an unlit bucket binds: fog off (minimum opacity
/// 1, height falloff 1e-4), zeros elsewhere [ORACLE2 tags pt-mine, a2,
/// disclaimer: the same block in the tunnels, the treasure room and the
/// recap].
Uint8List _unlitLightEnv(S2Frame f) => _unlit[f.index] ??=
    (S2ConstantBlock(f.index.members[6]!)
          ..put('sLightEnvFogMinOpacity', 1)
          ..put('sLightEnvFogHeightFalloff', 1e-4))
        .bytes;

final _unlit = Expando<Uint8List>('s2 unlit particle light env');

/// The bucket's textures: the sprite's atlas by its d3dtx sampler state,
/// the property maps (filtered where the program's sampler records say so:
/// position, orientation and the 3D rotation map; the rest point-sampled),
/// clamped, and for a lit bucket the light grid and depth parameters the
/// lit meshes bind. [ORACLE2 tag pt-mine, eid 3201]
Map<String, (S2TextureRef, S2SamplerState?)> _textures(
  S2Frame f,
  S2Particles ps,
  S2EmitterKeys k,
  S2Emitter e,
  S2ParticleFile? file,
  List<List<int>> records,
) {
  final out = <String, (S2TextureRef, S2SamplerState?)>{
    ...s2MeshEngineTextures(f),
  };
  if (e.sprite?.texture case final png?) {
    final stem = png.substring(0, png.length - '.png'.length);
    final info = f.builder.assets.texture(stem);
    out['Sampler_sDiffuseMap'] = (
      S2FileTexture(stem, srgb: info?.srgb ?? false),
      s2TextureSampler(info?.samplerState ?? 0x11, anisotropy: 1),
    );
  }
  final maps = file?.maps ?? const <S2ConstantTexture>[];
  const names = [
    'Sampler_sParticlePositionMap',
    'Sampler_sParticleOrientationMap',
    'Sampler_sParticleColorMap',
    'Sampler_sParticleRotation3DMap',
  ];
  for (var i = 0; i < names.length && i < maps.length; i++) {
    out[names[i]] = (
      maps[i],
      _filtered(records, _firstMapRecord + i) ? _linearClamp : _pointClamp,
    );
  }
  return out;
}

/// The position map's parameter (Sampler_sParticlePositionMap, 119) less
/// the first texture parameter's (44), as a sampler record names it; the
/// other maps follow it.
const _firstMapRecord = 75;

/// Whether a program's sampler records filter parameter record [r].
bool _filtered(List<List<int>> records, int r) => records.any(
  (s) => s.length >= 3 && s[0] == r && s[2] & 0x100 != 0 && s[1] & 0x100 != 0,
);

const _linearClamp = S2SamplerState(
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: s2MaxLod,
);
const _pointClamp = S2SamplerState(
  minLinear: false,
  magLinear: false,
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: s2MaxLod,
);
