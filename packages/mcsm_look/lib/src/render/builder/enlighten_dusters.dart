import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../buffers/light_env_buffers.dart';
import '../buffers/scene_buffers.dart';
import '../constant_block.dart';
import '../frame_plan.dart';
import '../frame_source.dart';
import '../lighting/light_env.dart';
import '../lighting/light_env_model.dart';
import 'frame_builder.dart';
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

// alloc-cold: frames with a pass due: a light first gathered or changed, and
// each frame a Moveable shadowed light moves (Jesse's carried torch)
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
    final shaderBlock = _shadowBlock(f, l, shadow, spot);
    final object = ConstantBlock(f.index.members[3]!)
      ..set('sWorldMatrix', const [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]);
    final sampler = _samplerSlot(f, cs);
    for (var i = 0; i < r.points.length; i++) {
      final n = r.points[i].length ~/ 8;
      if (n == 0) continue;
      final name = enlightenDustBuffer(i, r.scene, r.light);
      final words = (n + 31) >> 5;
      c.buffers[name] = BufferSpec(
        _readBackSize(words + 2),
        initial: _dustInitial(words, r.at),
        readBack: true,
      );
      final camera = ConstantBlock(f.index.members[0]!)
        ..setBits('sViewportInt', [n, 0, 0, 0]);
      c.dispatch(
        name,
        program,
        [(n + 31) >> 5, 1, 1],
        StageResources(
          blocks: {
            'BufferCamera': camera.bytes,
            'BufferObject': object.bytes,
            'BufferShadow': shaderBlock,
            'BufferScene': f.scene,
          },
          textures: {
            'sBufferDusterData': BufferTexture(
              r.points[i].buffer.asUint8List(
                r.points[i].offsetInBytes,
                r.points[i].lengthInBytes,
              ),
              'R32G32B32A32_FLOAT',
            ),
            'sBufferDusterVisibility': const TargetTexture(
              TargetNames.shadowAtlas,
              mips: 5,
              layers: 16,
            ),
          },
          samplers: {?sampler: _bilinearClamp},
          storage: {'RawU0': BufferRef(name)},
        ),
        keep: false,
      );
    }
  }
}

/// The read-back buffer of a duster pass: the system, the scene and the
/// light, which its reader parses back. The name is the same from update to
/// update, so the runner keeps one set of buffers per pass: named by update,
/// a moving shadowed light (a carried torch) made a set every frame.
String enlightenDustBuffer(int system, String scene, String light) =>
    'enlightenDust|$system|$scene|$light';

/// A duster pass's read-back buffer as its frame starts it: zeros, and in
/// the last two words, which the pass never writes, the bytes its [words]
/// take as read back and the update [at] it is due at, which the reader
/// takes back (enlightenReadBack).
Uint8List _dustInitial(int words, int at) {
  final size = _readBackSize(words + 2);
  // alloc: a pass's initial bytes, on frames with a pass due
  final b = Uint8List(size);
  ByteData.sublistView(b)
    ..setUint32(size - 8, _readBackSize(words), Endian.little)
    ..setUint32(size - 4, at, Endian.little);
  return b;
}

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
  for (final b
      in (f.index.shaders[cs]?.json['bindings'] as List? ?? const [])
          .cast<Map>()) {
    if (b['name'] == 'sBufferDusterVisibility' && b['sampler'] is int) {
      return b['sampler'] as int;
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
Uint8List _shadowBlock(BuildFrame f, EnvLight l, LightShadow s, bool spot) {
  final b = ConstantBlock(f.index.members[9]!)
    ..set('sShadowPosition', l.position)
    ..put('sShadowInvRadius', ucrt.r32(1 / ucrt.r32(l.radius)))
    ..set('sShadowViewport', [s.scale, s.scale, s.offsetX, s.offsetY])
    ..setBits('sShadowArrayIndex', [s.layer & 0xff]);
  if (spot) {
    final d = lightDirection(l.axisZ);
    b
      ..set('sShadowDirection', [-d[0], -d[1], -d[2]])
      ..put('sShadowCosOuterAngle', ucrt.cosf(ucrt.r32(l.outerAngle * 0.5)))
      ..set('sShadowMatrix0', spotShadowMatrix(l));
    return b.bytes;
  }
  final depth = pointShadowMatrices(l);
  final t = tetrahedralColumns;
  const names = [
    'sShadowMatrix0',
    'sShadowMatrix1',
    'sShadowMatrix2',
    'sShadowMatrix3',
  ];
  for (var k = 0; k < 4; k++) {
    final rows = <double>[
      for (var r = 0; r < 4; r++) ...[
        t[(3 * k) * 4 + r],
        t[(3 * k + 1) * 4 + r],
        depth[16 * k + 4 * r + 2],
        t[(3 * k + 2) * 4 + r],
      ],
    ];
    b.set(names[k], rows);
  }
  return b.bytes;
}
