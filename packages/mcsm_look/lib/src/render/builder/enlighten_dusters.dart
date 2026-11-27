import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:prismarine_frame/prismarine_frame.dart';

import '../buffers/light_env_buffers.dart';
import '../buffers/scene_buffers.dart';
import '../constant_block.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import 'effect_passes.dart';
import 'frame_targets.dart';

/// The duster pass of Enlighten's shadowed point and spot lights
/// (formats/s2/enlighten.md "The duster pass"): for each light whose pass
/// is due and that this frame's shadow phase gave a moment-map layer, once
/// per system, CS_EnlightenMakeDusters over the system's input points
/// against the frame's moment array at mip 3, after its mips; each pass's
/// visibility words go to a buffer the runner reads back once the GPU is
/// done ([enlightenDustBuffer] names it), for the session to hand to its
/// solver. A light without a layer stays due.
void addEnlightenDusters(BuildFrame f) {
  final source = f.source;
  if (source is! EnlightenSource) return;
  final requests = (source as EnlightenSource).dusterRequests;
  if (requests.isNotEmpty) _addDusters(f, requests);
}

// Each frame a Moveable shadowed light moves (Jesse's carried torch) its
// passes are due again: what they bind is kept per pass name, the light's
// BufferShadow goes through a frame role and the read-back buffer's initial
// bytes through a ring of three, so a steady frame makes nothing new.
void _addDusters(BuildFrame f, List<EnlightenDusterRequest> requests) {
  final c = f.context;
  for (final r in requests) {
    final shadow = f.lightShadows[r.light];
    if (shadow == null || shadow.layer & 0xff == 0xff) continue;
    final l = _light(f, r.light);
    if (l == null) continue;
    final spot = l.type == LightType.spot;
    final program = c.programOrNull(
      spot ? 'CS_EnlightenMakeDusters_Spot' : 'CS_EnlightenMakeDusters_Point',
    );
    final cs = program?.passes[0].compute;
    if (program == null || cs == null) continue;
    final sampler = _samplerSlot(f, cs);
    for (var i = 0; i < r.points.length; i++) {
      final n = r.points[i].length ~/ 8;
      if (n == 0) continue;
      final k = _kept(i, r.scene, r.light);
      final words = (n + 31) >> 5;
      c.buffers[k.name] = k.initial(words, r.at);
      if (k.n != n || !identical(k.members, f.index.members)) {
        k.setUp(n, f.index.members);
      }
      if (!identical(k.points, r.points[i])) k.pointsFrom(r.points[i]);
      // alloc: none: the table's scratch block, made once (a factory)
      final b = ConstantBlock.scratch(f.index.members[9]!);
      _shadowBlock(b, l, shadow, spot);
      k.blocks
        ..['BufferShadow'] = c.roleFrom(k.shadowRole, b)
        ..['BufferScene'] = f.scene;
      k.samplers.clear();
      if (sampler != null) k.samplers[sampler] = _bilinearClamp;
      c.dispatchFrom(
        k.name,
        program,
        k.groupsOf(words),
        blocks: k.blocks,
        textures: k.textures,
        samplers: k.samplers,
        storage: k.storage,
      );
    }
  }
}

/// What a duster pass binds, kept by its read-back buffer's name.
final class _DustPass {
  // alloc-cold: once per system, scene and light
  _DustPass(this.name)
    : shadowRole = FrameRole('$name|BufferShadow'),
      storage = {'RawU0': BufferRef(name)},
      textures = {
        'sBufferDusterVisibility': const TargetTexture(
          TargetNames.shadowAtlas,
          mips: 5,
          layers: 16,
        ),
      },
      blocks = {},
      samplers = {},
      _ring = List.filled(3, null),
      _views = List.filled(3, null);

  final String name;
  final FrameRole shadowRole;
  final Map<String, StorageRef> storage;
  final Map<String, Uint8List> blocks;
  final Map<String, TextureRef> textures;
  final Map<int, SamplerState> samplers;
  int n = -1;
  Object? members;
  Float32List? points;
  List<int> _groups = const [0, 1, 1];

  // alloc-cold: the camera and object blocks, when the system's point
  // count (or the slice's tables) change
  void setUp(int count, Map<int, Map<String, BufferMember>> tables) {
    n = count;
    members = tables;
    blocks['BufferCamera'] = (ConstantBlock(
      tables[0]!,
    )..setBits('sViewportInt', [count, 0, 0, 0])).bytes;
    blocks['BufferObject'] = (ConstantBlock(
      tables[3]!,
    )..set('sWorldMatrix', _identityRows)).bytes;
  }

  // alloc-cold: a view of the system's points, when the session gives new
  // ones
  void pointsFrom(Float32List p) {
    points = p;
    textures['sBufferDusterData'] = BufferTexture(
      p.buffer.asUint8List(p.offsetInBytes, p.lengthInBytes),
      'R32G32B32A32_FLOAT',
    );
  }

  /// The dispatch's groups for [words] (a group of 32 points a word).
  List<int> groupsOf(int words) =>
      _groups[0] == words ? _groups : _groupsFor(words);

  // alloc-cold: when the system's word count changes
  List<int> _groupsFor(int words) => _groups = [words, 1, 1];

  /// The read-back buffer's ring: three specs, so the bytes a plan still
  /// in flight uploads are written again only three passes on.
  final List<BufferSpec?> _ring;
  final List<ByteData?> _views;
  var _at = 0;

  /// The buffer for a pass of [words] due at update [at]: zeros, and in
  /// the last two words, which the pass never writes, the bytes its words
  /// take as read back and [at], which the reader takes back
  /// (enlightenReadBack).
  BufferSpec initial(int words, int at) {
    _at = (_at + 1) % 3;
    final size = _readBackSize(words + 2);
    final spec = _ring[_at];
    final b = spec == null || spec.size != size ? _slot(size) : spec;
    b.initial!.fillRange(0, size - 8, 0);
    _views[_at]!
      ..setUint32(size - 8, _readBackSize(words), Endian.little)
      ..setUint32(size - 4, at, Endian.little);
    return b;
  }

  // alloc-cold: a ring slot, once per size of the pass's words
  BufferSpec _slot(int size) {
    final bytes = Uint8List(size);
    _views[_at] = ByteData.sublistView(bytes);
    return _ring[_at] = BufferSpec(size, initial: bytes, readBack: true);
  }
}

const _identityRows = <double>[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];

final _passes = <String, _DustPass>{};

_DustPass _kept(int system, String scene, String light) {
  final byLight = _keptNames[scene]?[light];
  final p = byLight != null && system < byLight.length ? byLight[system] : null;
  return p ?? _newPass(system, scene, light);
}

// alloc-cold: once per system, scene and light
_DustPass _newPass(int system, String scene, String light) {
  final byLight = (_keptNames[scene] ??= {})[light] ??= [];
  while (byLight.length <= system) {
    byLight.add(null);
  }
  final name = enlightenDustBuffer(system, scene, light);
  return byLight[system] = _passes[name] ??= _DustPass(name);
}

final _keptNames = <String, Map<String, List<_DustPass?>>>{};

/// The read-back buffer of a duster pass: the system, the scene and the
/// light, which its reader parses back. The name is the same from update to
/// update, so the runner keeps one set of buffers per pass: named by update,
/// a moving shadowed light (a carried torch) made a set every frame.
String enlightenDustBuffer(int system, String scene, String light) =>
    'enlightenDust|$system|$scene|$light';

/// The moment array's sampler for the pass: bilinear, edges clamped.
/// [ORACLE2 adv_caveWonders duster]
const _bilinearClamp = SamplerState(
  mipLinear: false,
  address: ['clamp', 'clamp', 'clamp'],
);

/// Bytes for [words] u32 words as the runner reads a buffer back (rows of
/// at most 4096 texels of 4 bytes).
int _readBackSize(int words) =>
    words <= 4096 ? words * 4 : (words + 4095) ~/ 4096 * 4096 * 4;

EnvLight? _light(BuildFrame f, String name) {
  for (final rec in f.lights.records) {
    if (rec.light.name == name) return rec.light;
  }
  return null;
}

int? _samplerSlot(BuildFrame f, String cs) {
  final had = _slots[f.index]?[cs];
  return had != null ? (had < 0 ? null : had) : _findSlot(f, cs);
}

final _slots = Expando<Map<String, int>>('duster sampler slots');

// alloc-cold: once per program and shader index
int? _findSlot(BuildFrame f, String cs) {
  final slots = _slots[f.index] ??= {};
  slots[cs] = -1;
  for (final b
      in (f.index.shaders[cs]?.json['bindings'] as List? ?? const [])
          .cast<Map>()) {
    if (b['name'] == 'sBufferDusterVisibility' && b['sampler'] is int) {
      return slots[cs] = b['sampler'] as int;
    }
  }
  return null;
}

/// The light's BufferShadow as the pass reads it: position, 1/radius, its
/// atlas region (scale xy, offset zw), layer, a spot's axis toward the
/// light and cosine cut-off, and the projection rows that take a point less
/// the light's position (row 3 the constant): a spot's matrix, or a point
/// light's four tetrahedral faces (u, v and w from the scene's tetrahedral
/// columns, the depth column the light's).
void _shadowBlock(ConstantBlock b, EnvLight l, LightShadow s, bool spot) {
  b
    ..set('sShadowPosition', l.position)
    ..put('sShadowInvRadius', ucrt.r32(1 / ucrt.r32(l.radius)))
    ..put4('sShadowViewport', s.scale, s.scale, s.offsetX, s.offsetY)
    ..putBits('sShadowArrayIndex', s.layer & 0xff);
  if (spot) {
    final d = lightDirection(l.axisZ);
    b
      ..put3('sShadowDirection', -d[0], -d[1], -d[2])
      ..put('sShadowCosOuterAngle', ucrt.cosf(ucrt.r32(l.outerAngle * 0.5)))
      ..set('sShadowMatrix0', spotShadowMatrix(l));
    return;
  }
  final depth = pointShadowMatrices(l);
  final t = tetrahedralColumns;
  const names = [
    'sShadowMatrix0',
    'sShadowMatrix1',
    'sShadowMatrix2',
    'sShadowMatrix3',
  ];
  final rows = _rows;
  for (var k = 0; k < 4; k++) {
    for (var r = 0; r < 4; r++) {
      rows
        ..[4 * r] = t[(3 * k) * 4 + r]
        ..[4 * r + 1] = t[(3 * k + 1) * 4 + r]
        ..[4 * r + 2] = depth[16 * k + 4 * r + 2]
        ..[4 * r + 3] = t[(3 * k + 2) * 4 + r];
    }
    b.set(names[k], rows);
  }
}

final _rows = Float64List(16);
