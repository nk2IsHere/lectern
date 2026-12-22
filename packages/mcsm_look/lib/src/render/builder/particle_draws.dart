import 'dart:collection';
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
import 'frame_context.dart';
import 'mesh_draws.dart';
import 'mesh_resources.dart';
import 'particle_glow.dart';
import 'particle_state.dart';
import 'role_pool.dart';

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
  // alloc: once per frame memory
  final memos = _memosOf[ps] ??= _BucketMemos();
  memos
    ..frame += 1
    ..drawn = 0;
  ps.store.writeLooks();
  // With the plan's store the fills write into its blocks, each with room
  // for all its bucket's particles, in one stage of the particle store.
  final blocks = ps.blocks;
  final pending = memos.pending..clear();
  for (final b in ps.buckets.values) {
    if (b.count == 0 || b.emitters.isEmpty) continue;
    final memo = _prepare(f, ps, memos, b, planes);
    if (memo == null) continue;
    pending.add(b);
    if (blocks == null) continue;
    final block = memo.block = blocks.reserve(b.count * 4 * memo.layout.stride);
    ps.store.wantFill(
      b.id,
      memo.layout,
      memo.position.storage,
      memo.forward.storage,
      memo.sprite,
      memo.gain,
      blocks.addressOf(block),
    );
  }
  if (blocks != null) ps.store.fill();
  for (var i = 0; i < pending.length; i++) {
    final b = pending[i], memo = memos.keeps[b]!;
    Uint8List bytes;
    int count;
    if (blocks == null) {
      (bytes, count) = fillBucket(
        b,
        memo.layout,
        FillView(memo.position, memo.forward),
        sprite: memo.sprite,
        gain: memo.gain,
        into: memo.vertices,
      );
    } else {
      final block = memo.block!;
      memo.block = null;
      count = ps.store.drawn(b.id);
      if (count == 0) {
        blocks.unreserve(block);
        continue;
      }
      bytes = blocks.trim(block, count * 4 * memo.layout.stride);
      ps.reserved.add(bytes);
    }
    final d = _finish(f, ps, memos, b, memo, bytes, count);
    if (d != null) out.add(d);
  }
  memos.sweep();
  return out;
}

/// The memo of bucket [b] with this frame's layout, camera in the bucket's
/// space, sprite and gain for its fill. Null for a bucket out of view.
_BucketMemo? _prepare(
  BuildFrame f,
  FrameParticles ps,
  _BucketMemos memos,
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
  final wide = f.prefs.extendedRange;
  final memo =
      memos.keeps[b] ??
      // alloc: a bucket's first draw
      (memos.keeps[b] = _BucketMemo(_bucketRoles.take()));
  memo
    ..layout =
        fillLayouts[(facing ? 1 : 0) |
            (k.rotation3d ? 2 : 0) |
            (k.lighting ? 4 : 0) |
            (wide ? 8 : 0)]
    ..sprite = ps.store.sprites.rowOf(e.sprite)
    ..gain = wide && _glows(k, e) ? f.prefs.particleGain : 1;
  memo
    ..emitter = e
    ..position.setFrom(pos)
    ..forward.setFrom(fwd);
  return memo;
}

/// The draw of bucket [b] with the [count] particles of [bytes] that its
/// fill wrote, null for none.
ParticleBucketDraw? _finish(
  BuildFrame f,
  FrameParticles ps,
  _BucketMemos memos,
  Bucket b,
  _BucketMemo memo,
  Uint8List bytes,
  int count,
) {
  if (count == 0) return null;
  final e = memo.emitter!, k = e.keys, layout = memo.layout;
  final lit = k.lighting && k.envLightGroup != -2;
  final wide = layout.wideColour;
  if (memo.frame != memos.frame) memos.drawn++;
  memo.frame = memos.frame;
  final file = k.properties == null ? null : ps.file(k.properties!);
  final mode = k.alphaMode == -1 ? (e.sprite?.blendMode ?? 1) : k.alphaMode;
  final alphaTest = const {2, 3, 4, 11, 12, 13, 14}.contains(mode);
  final air = (f.builder.surfaceLight?.airEnd ?? 0) > 0 ? _airOf(mode) : 0;
  // The program, its registers and the state while the emitter's keys,
  // property file, mode and lighting are the same (perf: the features,
  // registers and state per bucket a frame).
  var made = memo.prog != null;
  if (!identical(memo.keys, k) ||
      !identical(memo.file, file) ||
      memo.mode != mode ||
      memo.lit != lit ||
      memo.wide != wide ||
      memo.air != air ||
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
      ..air = air
      ..features = features
      ..prog = _program(features, air)
      ..records = programSamplers('Particle', features)
      // An input that the layout lacks reads the position stream. A
      // bucket's form leaves such an input unread, except a strip's
      // TEXCOORD1, which the fill does not write.
      ..registers = <int, (String, int)>{
        for (final (location, input) in particleInputs.indexed)
          location: attrs[input] ?? stream,
      }
      ..state = _state(mode, k.depthTest, alphaTest)
      ..blocksMade = null
      ..texturesMade = null;
    made = false;
  }
  final roles = memo.roles;
  // The vertices, their indices and the bucket's place go by role as this
  // frame's bytes. The draw then stays the same object while they change.
  final context = f.context;
  final vertices = context.role(roles[0], bytes);
  context.slots?.markRewritten(bytes);
  final indices = context.role(roles[1], memo.indicesFor(count));
  final blocks = _blocks(f, k, e, lit, b.localSpace, memo);
  final textures = _textures(f, ps, k, e, file, memo);
  final width = context.width, height = context.height;
  if (made &&
      identical(memo.blocks, blocks) &&
      identical(memo.textures, textures) &&
      memo.stride == layout.stride &&
      memo.width == width &&
      memo.height == height) {
    return (memo.layer, memo.draw!);
  }
  memo
    ..blocks = blocks
    ..textures = textures
    ..stride = layout.stride
    ..width = width
    ..height = height;
  final layer = (k.renderLayer + k.layerBias).clamp(-0x8000, 0x7fff) + 0x8000;
  memo.layer = (layer << 10 | 0x3ff) << 10;
  memo.draw = _newDraw(context, b, memo, lit, vertices, indices, layout.stride);
  return (memo.layer, memo.draw!);
}

// alloc-cold: a bucket's first draw, or one with other keys, blocks,
// textures or view size.
DrawPlan _newDraw(
  FrameContext context,
  Bucket b,
  _BucketMemo memo,
  bool lit,
  Uint8List vertices,
  Uint8List indices,
  int stride,
) {
  final prog = memo.prog!;
  StageResources res(
    String stage,
    List<String> blockNames,
    List<String> textureNames,
  ) {
    final blocks = memo.blocks!, textures = memo.textures!;
    final r = StageResources();
    for (final name in blockNames) {
      if (blocks[name] case final bytes?) {
        r.blocks[name] = bytes;
      } else if (lit || !_litBlocks.contains(name)) {
        context.warnings.add('particles $stage: no $name');
      }
    }
    for (final (slot, name) in textureNames.indexed) {
      final t = textures[name];
      if (t == null) {
        if (_reads(name, memo.features!)) {
          context.warnings.add('particles $stage: no texture $name');
        }
        continue;
      }
      r.textures[name] = t.$1;
      if (t.$2 != null) r.samplers[slot] = t.$2!;
    }
    return r;
  }

  return DrawPlan(
    label: 'particles ${b.key}',
    vertex: prog.vertex,
    pixel: prog.pixel,
    constants: prog.constants,
    geometry: InlineGeometry(
      vertices,
      stride,
      memo.registers!,
      0,
      indices: indices,
    ),
    state: memo.state!,
    viewport: [0, 0, memo.width.toDouble(), memo.height.toDouble(), 0, 1],
    vertexResources: res(
      'vertex',
      particleVertexBlocks,
      particleVertexTextures,
    ),
    pixelResources: res(
      'pixel',
      particlePixelBlocks,
      memo.air == 0 ? particlePixelTextures : particleAirTextures,
    ),
  );
}

/// Returns true for a bucket of glowing particles that lights its
/// surroundings: a glowing sprite (particle_glow.dart) drawn over the picture
/// or added to it, not multiplied or subtracted.
bool _glows(EmitterKeys k, Emitter e) {
  final mode = k.alphaMode == -1 ? (e.sprite?.blendMode ?? 1) : k.alphaMode;
  return !const {6, 7, 9, 13, 14}.contains(mode) && glowingParticle(k.sprite);
}

/// The shared quad indices, grown as a draw needs.
Uint8List _quadsFor(int count) {
  if (count > _quadCount) {
    _quadCount = math.max(count, _quadCount * 2);
    _quads = quadIndices(_quadCount);
  }
  return _quads;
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
const _airForms = [
  [0],
  [1],
  [2],
];

/// The program of the app's effect particle/particle for the exe's
/// [features], each specialized feature on where its exe feature is, with
/// the value [air] of its static AIR.
// alloc-cold: once per change of a bucket's keys.
EffectProgram _program(List<String> features, int air) =>
    _forms.program(_airForms[air], [
      for (final c in _forms.effect.constants)
        features.contains(_exeFeature(c.name)) ? 1 : 0,
    ]);

/// The use of a look's air in blend mode [mode]: 1 for a particle that
/// covers the scene behind it, 2 for one that adds to it and 0 for the
/// others.
int _airOf(int mode) => switch (mode) {
  5 || 8 => 2,
  6 || 7 || 9 || 13 || 14 => 0,
  _ => 1,
};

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

/// The textures of the pixel stage with a look's air.
const particleAirTextures = [...particlePixelTextures, 'Sampler_sLookAir'];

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
/// program, registers and state for its keys, its three own blocks while
/// their values hold, its maps of blocks and textures, its roles and its
/// draw.
final class _BucketMemo {
  _BucketMemo(this.roles);

  /// The roles of its vertices, indices and BufferObject.
  final List<FrameRole> roles;
  // alloc: once per bucket
  final vertices = FillBuffer();

  /// This frame's fill inputs ([_prepare]) and its reserved block.
  ParticleLayout layout = fillLayouts[0];
  // alloc: once per bucket
  final position = Vector3.zero();
  // alloc: once per bucket
  final forward = Vector3.zero();
  int sprite = 0;
  double gain = 1;
  Uint8List? block;
  Emitter? emitter;
  Object? keys, file;
  int mode = -1, air = 0;
  bool lit = false, wide = false;
  List<String>? features;
  EffectProgram? prog;
  List<List<int>>? records;
  Map<int, (String, int)>? registers;
  DrawState? state;
  ConstantBlock? particle, object, instance;

  /// The maps of blocks and textures, the inputs of each and the draw made
  /// with them, with its sort key.
  Map<String, Uint8List>? blocks, blocksMade;
  Map<String, Uint8List>? lights;
  Map<String, (TextureRef, SamplerState?)>? textures, texturesMade;
  Map<String, (TextureRef, SamplerState?)>? engine;
  String? stem;
  DrawPlan? draw;
  int layer = 0, stride = 0, width = 0, height = 0, frame = -1;

  /// The indices of its last count of quads, a view of the shared ones.
  Uint8List? _indices;
  Uint8List? _quadsOf;
  int _quadsAt = -1;

  Uint8List indicesFor(int count) {
    final quads = _quadsFor(count);
    final had = _indices;
    if (had != null && _quadsAt == count && identical(_quadsOf, quads)) {
      return had;
    }
    _quadsAt = count;
    _quadsOf = quads;
    // alloc: a bucket's count of quads that changed
    return _indices = Uint8List.sublistView(quads, 0, count * 12);
  }
}

/// The roles of a bucket's draw.
final _bucketRoles = RolePool('particles', const [
  'vertices',
  'indices',
  'BufferObject',
]);

/// The buckets of a frame's particles with their memos, the count of its
/// frames and the buckets drawn in the last.
final class _BucketMemos {
  // alloc: once per frame memory
  final keeps = HashMap<Bucket, _BucketMemo>.identity();
  int frame = 0, drawn = 0;

  /// The buckets that wait for this frame's fill stage.
  // alloc: once per frame memory
  final pending = <Bucket>[];

  /// Lets go of the memos of the buckets that did not draw in this frame and
  /// gives their roles back.
  void sweep() {
    if (keeps.length != drawn) _drop();
  }

  // alloc-cold: a bucket that stopped drawing.
  void _drop() {
    keeps.removeWhere((_, m) {
      if (m.frame == frame) return false;
      _bucketRoles.give(m.roles);
      return true;
    });
  }
}

final _memosOf = Expando<_BucketMemos>('particle bucket memos');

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
  // The camera, the scene, the lights and the bucket's place by role.
  final objectRole = f.context.role(memo.roles[2], object.bytes);
  final lights = lit
      ? drawLightRoles(f, k.envLightGroup.clamp(0, 19), 2)
      : null;
  final had = memo.blocksMade;
  if (had != null &&
      identical(memo.lights, lights) &&
      identical(had['BufferParticle'], particle.bytes) &&
      identical(had['BufferInstance'], instance.bytes) &&
      (lit || identical(had['BufferLightEnv'], _unlitLightEnv(f)))) {
    return had;
  }
  memo.lights = lights;
  // alloc-cold: a bucket's blocks with other values
  return memo.blocksMade = {
    'BufferCamera': f.cameraRole(),
    'BufferScene': f.sceneRole(),
    'BufferObject': objectRole,
    'BufferParticle': particle.bytes,
    'BufferInstance': instance.bytes,
    if (lights != null) ...lights else 'BufferLightEnv': _unlitLightEnv(f),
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
  _BucketMemo memo,
) {
  final engine = meshEngineTextures(f);
  final stem = e.sprite?.texture;
  final had = memo.texturesMade;
  if (had != null && identical(memo.engine, engine) && memo.stem == stem) {
    return had;
  }
  memo
    ..engine = engine
    ..stem = stem;
  final records = memo.records!;
  // alloc-cold: a bucket's textures with other inputs
  final out = memo.texturesMade = <String, (TextureRef, SamplerState?)>{
    ...engine,
  };
  if (stem != null) {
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
