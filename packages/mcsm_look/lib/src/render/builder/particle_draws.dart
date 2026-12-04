import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_particles/minecraft2.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:vector_math/vector_math.dart';

import '../constant_block.dart';
import '../lighting/light_env.dart';
import '../materials/program_choice.dart';
import '../materials/program_samplers.dart';
import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'mesh_draws.dart';
import 'mesh_resources.dart';
import 'particle_glow.dart';
import 'particle_state.dart';

/// A particle bucket's draw in the main pass and its key in the blended
/// list (below the kind): Render Layer plus Layer Bias, and the depth
/// field fixed at 0x3ff, so a bucket draws after the blended meshes of its
/// layer (formats/s2/particles.md "Where particles draw").
typedef ParticleBucketDraw = (int, DrawPlan);

/// The frame's particle draws, one per bucket with particles in view, in
/// the order the buckets were made.
List<ParticleBucketDraw> particleDraws(BuildFrame f) {
  final ps = f.memory.particles;
  if (ps == null || ps.buckets.isEmpty) return const [];
  final planes = frustumPlanes(Float32List.sublistView(f.camera, 0, 64));
  final out = <ParticleBucketDraw>[];
  for (final b in ps.buckets.values) {
    if (b.particles.isEmpty || b.emitters.isEmpty) continue;
    final d = _draw(f, ps, b, planes);
    if (d != null) out.add(d);
  }
  return out;
}

ParticleBucketDraw? _draw(
  BuildFrame f,
  FrameParticles ps,
  Bucket b,
  List<double> planes,
) {
  final e = b.emitters.first, k = e.keys;
  final box = _box;
  if (!b.boxInto(box)) return null;
  final world = b.localSpace ? e.world : Matrix4.identity();
  if (!boxInView(box, world.storage, planes)) return null;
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
  var fwd = quatRotate(q, Vector3(0, 0, 1));
  if (b.localSpace) {
    final inv = Matrix4.inverted(world);
    pos = inv.transformed3(pos);
    fwd = inv.rotated3(fwd);
  }
  final facing = k.geometry == 3 || k.geometry == 5 || k.faceDirection;
  final lit = k.lighting && k.envLightGroup != -2;
  final wide = f.prefs.extendedRange;
  final layout = ParticleLayout(
    facing: facing,
    rotation3d: k.rotation3d,
    lighting: k.lighting,
    wideColour: wide,
  );
  final runs = e.sprite?.animations ?? const <SpriteAnimation>[];
  final (bytes, count) = fillBucket(
    b,
    layout,
    FillView(pos, fwd),
    // start × 65536 + count (fillBucket); a fixed frame (Type Random's,
    // a negative index) names no run.
    run: (p) => p.frameIndex >= 0 && p.frameIndex < runs.length
        ? runs[p.frameIndex].start * 65536 + runs[p.frameIndex].count
        : 1,
    gain: wide && _glows(k, e) ? f.prefs.particleGain : 1,
  );
  if (count == 0) return null;
  final file = k.properties == null ? null : ps.file(k.properties!);
  final mode = k.alphaMode == -1 ? (e.sprite?.blendMode ?? 1) : k.alphaMode;
  final alphaTest = const {2, 3, 4, 11, 12, 13, 14}.contains(mode);
  // The program, its registers and the state while the emitter's keys,
  // property file, mode and lighting are the same (perf: the features,
  // registers and state per bucket a frame).
  final memo = _memos[b] ??= _BucketMemo();
  if (!identical(memo.keys, k) ||
      !identical(memo.file, file) ||
      memo.mode != mode ||
      memo.lit != lit ||
      memo.wide != wide ||
      memo.prog == null) {
    final features = _features(k, file, alphaTest, lit);
    final attrs = layout.attributes;
    final stream = attrs[particleInputs.first]!;
    memo
      ..keys = k
      ..file = file
      ..mode = mode
      ..lit = lit
      ..wide = wide
      ..features = features
      ..prog = _program(features)
      ..records = programSamplers('Particle', features)
      // An input that the layout lacks reads the position stream. A
      // bucket's form leaves such an input unread, except a strip's
      // TEXCOORD1, which the fill does not write.
      ..registers = <int, (String, int)>{
        for (final (location, input) in particleInputs.indexed)
          location: attrs[input] ?? stream,
      }
      ..state = _state(mode, k.depthTest, alphaTest);
  }
  final prog = memo.prog!;
  final features = memo.features!;
  final registers = memo.registers!;
  final blocks = _blocks(f, k, e, lit, b.localSpace, memo);
  final textures = _textures(f, ps, k, e, file, memo.records!);
  StageResources res(
    String stage,
    List<String> blockNames,
    List<String> textureNames,
  ) {
    final r = StageResources();
    for (final name in blockNames) {
      if (blocks[name] case final bytes?) {
        r.blocks[name] = bytes;
      } else if (lit || !_litBlocks.contains(name)) {
        f.context.warnings.add('particles $stage: no $name');
      }
    }
    for (final (slot, name) in textureNames.indexed) {
      final t = textures[name];
      if (t == null) {
        if (_reads(name, features)) {
          f.context.warnings.add('particles $stage: no texture $name');
        }
        continue;
      }
      r.textures[name] = t.$1;
      if (t.$2 != null) r.samplers[slot] = t.$2!;
    }
    return r;
  }

  final layer = (k.renderLayer + k.layerBias).clamp(-0x8000, 0x7fff) + 0x8000;
  final plan = DrawPlan(
    label: 'particles ${b.key} ($count)',
    vertex: prog.vertex,
    pixel: prog.pixel,
    constants: prog.constants,
    geometry: InlineGeometry(
      bytes,
      layout.stride,
      registers,
      count * 6,
      indices: _indices(count),
    ),
    state: memo.state!,
    viewport: [
      0,
      0,
      f.context.width.toDouble(),
      f.context.height.toDouble(),
      0,
      1,
    ],
    vertexResources: res(
      'vertex',
      particleVertexBlocks,
      particleVertexTextures,
    ),
    pixelResources: res('pixel', particlePixelBlocks, particlePixelTextures),
  );
  return ((layer << 10 | 0x3ff) << 10, plan);
}

/// Returns true for a bucket of glowing particles that lights its
/// surroundings: a glowing sprite (particle_glow.dart) drawn over the picture
/// or added to it, not multiplied or subtracted.
bool _glows(EmitterKeys k, Emitter e) {
  final mode = k.alphaMode == -1 ? (e.sprite?.blendMode ?? 1) : k.alphaMode;
  return !const {6, 7, 9, 13, 14}.contains(mode) && glowingParticle(k.sprite);
}

/// The shared quad indices, grown as a draw needs (one object per size
/// the runner keeps).
Uint8List _indices(int count) {
  if (count > _quadCount) {
    _quadCount = math.max(count, _quadCount * 2);
    _quads = quadIndices(_quadCount);
  }
  return Uint8List.sublistView(_quads, 0, count * 12);
}

final _identity = Matrix4.identity().storage;

final _box = Float64List(6);

int _quadCount = 0;
Uint8List _quads = Uint8List(0);

/// The bucket's state: no culling, depth tested greater-equal (reversed)
/// without writing, target 0 blended by its mode with alpha zeroed (the
/// alpha-test modes unblended), the glow target masked off. [ORACLE2 ep201
/// Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s, tag pt-mine, eid 3201;
/// recap tags shplaza, disclaimer; BeaconTown tag walk2-struggle]
DrawState _state(int mode, bool depthTest, bool alphaTest) => DrawState(
  cull: 'none',
  frontCounterClockwise: true,
  depthTest: depthTest,
  depthWrite: false,
  depthFunc: 'greaterEqual',
  blends: [
    Blend(
      enabled: !alphaTest,
      color: alphaTest ? const ['zero', 'zero', 'add'] : blendFactors(mode),
      alpha: const ['zero', 'zero', 'add'],
    ),
    const Blend(
      color: ['zero', 'zero', 'add'],
      alpha: ['zero', 'zero', 'add'],
      writeMask: 0,
    ),
  ],
);

/// The features of Particle of Minecraft2.exe that a bucket's emitter keys
/// choose by their geometry, rotation, facing, animation, depth, lighting
/// and alpha test.
// alloc-cold: once per change of a bucket's keys.
List<String> _features(
  EmitterKeys k,
  ParticleFile? file,
  bool alphaTest,
  bool lit,
) => [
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

final _forms = EffectForms(effectTable['particle/particle']!);

/// The program of the app's effect particle/particle for the exe's
/// [features], each specialized feature on where its exe feature is.
// alloc-cold: once per change of a bucket's keys.
EffectProgram _program(List<String> features) => _forms.program(const [], [
  for (final c in _forms.effect.constants)
    features.contains(_exeFeature(c.name)) ? 1 : 0,
]);

String _exeFeature(String name) => switch (name) {
  'SOFT_DEPTH_TEST' || 'ENV_LIGHTING' || 'ALPHA_TEST' => name,
  _ => 'PARTICLE_$name',
};

/// The vertex inputs of the effect particle/particle by location, each a
/// semantic and its index.
const particleInputs = [
  ('POSITION', 0),
  ('TANGENT', 0),
  ('COLOR', 0),
  ('COLOR', 1),
  ('NORMAL', 0),
  ('NORMAL', 1),
  ('TEXCOORD', 0),
  ('TEXCOORD', 1),
  ('TEXCOORD', 2),
];

/// The blocks and textures of the stages of particle/particle. The textures
/// that a stage samples come first, the i-th with the sampler `s<i>`.
const particleVertexBlocks = [
  'BufferCamera',
  'BufferObject',
  'BufferParticle',
  'BufferLightEnv',
  'BufferLightAmbient',
  'BufferLightEnvData_High',
];
const particlePixelBlocks = [
  'BufferScene',
  'BufferCamera',
  'BufferLightEnv',
  'BufferInstance',
];
const particleVertexTextures = [
  'Sampler_sParticlePositionMap',
  'Sampler_sParticleOrientationMap',
  'Sampler_sParticleColorMap',
  'Sampler_sParticleRotation3DMap',
  'Sampler_sLightGrid',
  'sLightEnvDepthParameters',
];
const particlePixelTextures = [
  'Sampler_sDiffuseMap',
  'Sampler_sLinearDepthMap',
];

/// The blocks that only a lit bucket binds.
const _litBlocks = {'BufferLightAmbient', 'BufferLightEnvData_High'};

/// Returns true for a texture that the program with the exe's [features]
/// reads. The runner binds zeros for the others.
bool _reads(String texture, List<String> features) => switch (texture) {
  'Sampler_sParticleRotation3DMap' =>
    features.contains('PARTICLE_ROTATION_3D_TEXTURE') &&
        !features.contains('PARTICLE_FACING') &&
        !features.contains('PARTICLE_FACING_3D'),
  'Sampler_sLightGrid' ||
  'sLightEnvDepthParameters' => features.contains('ENV_LIGHTING'),
  'Sampler_sLinearDepthMap' => features.contains('SOFT_DEPTH_TEST'),
  _ => true,
};

/// What a bucket's draw is made of that holds from frame to frame: its
/// program, registers and state for its keys, and its three own blocks
/// while their values hold.
final class _BucketMemo {
  Object? keys, file;
  int mode = -1;
  bool lit = false, wide = false;
  List<String>? features;
  EffectProgram? prog;
  List<List<int>>? records;
  Map<int, (String, int)>? registers;
  DrawState? state;
  ConstantBlock? particle, object, instance;
}

final _memos = Expando<_BucketMemo>('particle bucket memos');

/// [made] (a scratch block just filled) as [had] when it holds the same
/// bits, else a block of its own (perf: three blocks per bucket a frame).
ConstantBlock _keptBlock(ConstantBlock? had, ConstantBlock made) {
  if (had != null && had.sameAs(made)) return had;
  return ConstantBlock(made.members)..scalars.setAll(0, made.scalars);
}

Map<String, Uint8List> _blocks(
  BuildFrame f,
  EmitterKeys k,
  Emitter e,
  bool lit,
  bool local,
  _BucketMemo memo,
) {
  final m = f.index.members;
  final particle = memo.particle = _keptBlock(
    memo.particle,
    ConstantBlock.scratch(m[10]!)
      ..put2(
        'sTextureSheetParams',
        (e.sprite?.columns ?? 1).toDouble(),
        (e.sprite?.rows ?? 1).toDouble(),
      )
      ..put2('sParticlePivotParams', k.pivotX, k.pivotY)
      ..put2(
        'sParticleLinearDepthAlphaScaleBias',
        k.linearDepthAlphaScale,
        k.linearDepthAlphaBias,
      ),
  );
  final scratch = ConstantBlock.scratch(m[3]!);
  final w = local ? e.world.storage : _identity;
  for (var r = 0; r < 3; r++) {
    final a = w[r], b = w[4 + r], c = w[8 + r], d = w[12 + r];
    scratch
      ..put4('sWorldMatrix', a, b, c, d, element: r)
      ..put4('sPrevWorldMatrix', a, b, c, d, element: r);
  }
  final object = memo.object = _keptBlock(memo.object, scratch);
  final instance = memo.instance = _keptBlock(
    memo.instance,
    ConstantBlock.scratch(m[4]!)
      ..put4('sLightmapTransform', 0, 0, 1, 1)
      ..put('sAlphaRef', k.alphaRef),
  );
  return {
    'BufferCamera': f.camera,
    'BufferScene': f.scene,
    'BufferObject': object.bytes,
    'BufferParticle': particle.bytes,
    'BufferInstance': instance.bytes,
    if (lit)
      ...drawLightBlocks(f, k.envLightGroup.clamp(0, 19), 2)
    else
      'BufferLightEnv': _unlitLightEnv(f),
  };
}

/// The light environment an unlit bucket binds: fog off (minimum opacity
/// 1, height falloff 1e-4), zeros elsewhere [ORACLE2 tags pt-mine, a2,
/// disclaimer: the same block in the tunnels, the treasure room and the
/// recap].
Uint8List _unlitLightEnv(BuildFrame f) => _unlit[f.index] ??=
    (ConstantBlock(f.index.members[6]!)
          ..put('sLightEnvFogMinOpacity', 1)
          ..put('sLightEnvFogHeightFalloff', 1e-4))
        .bytes;

final _unlit = Expando<Uint8List>('s2 unlit particle light env');

/// The bucket's textures. The sprite's atlas samples by its d3dtx sampler
/// state. The property maps are clamped, filtered where the exe program's
/// sampler records say so and point-sampled elsewhere. The records filter
/// the position, orientation and 3D rotation maps. The light grid, the depth
/// parameters and the linear depth are those that the meshes bind.
/// [ORACLE2 tag pt-mine, eid 3201]
Map<String, (TextureRef, SamplerState?)> _textures(
  BuildFrame f,
  FrameParticles ps,
  EmitterKeys k,
  Emitter e,
  ParticleFile? file,
  List<List<int>> records,
) {
  final out = <String, (TextureRef, SamplerState?)>{...meshEngineTextures(f)};
  if (e.sprite?.texture case final png?) {
    final stem = png.substring(0, png.length - '.png'.length);
    final info = f.builder.assets.texture(stem);
    out['Sampler_sDiffuseMap'] = (
      FileTexture(stem, srgb: info?.srgb ?? false),
      textureSampler(info?.samplerState ?? 0x11, anisotropy: 1),
    );
  }
  final maps = file?.maps ?? const <ConstantTexture>[];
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

const _linearClamp = SamplerState(
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: maxLod,
);
const _pointClamp = SamplerState(
  minLinear: false,
  magLinear: false,
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
  maxLod: maxLod,
);
