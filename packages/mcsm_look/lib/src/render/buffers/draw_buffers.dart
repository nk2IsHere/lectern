import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import '../exe_matrix.dart';
import '../materials/mesh_streams.dart';

/// What BufferObject reads from a mesh agent, by the render property each
/// field mirrors (formats/s2/shaders.md "BufferObject").
class ObjectInputs {
  const ObjectInputs({
    this.alpha = -1,
    this.alphaMultiply = 1,
    this.materialTime = 0,
    this.rimBumpScale = 0,
    this.diffuseColor = const [1, 1, 1, 1],
    this.receiveShadowsIntensity = 1,
    this.receiveShadowsDoublesided = false,
    this.brushScale = 0,
    this.brushNearDetailBias = 0,
    this.brushFarDetailBias = 0,
    this.brushForceEnable = false,
    this.brushScaleByVertex = false,
    this.maskWrite = 0,
    this.maskTest = 0,
    this.enlightenUvTransform = const [1, 1, 0, 0],
    this.globalScale = 1,
    this.axisScale = const [1, 1, 1],
  });

  /// `Render Constant Alpha` (< 0: off) and `… Multiply`.
  final double alpha, alphaMultiply;

  /// `Render Material Time`, `Render Rim Bump Scale`.
  final double materialTime, rimBumpScale;

  /// `Render Diffuse Color` (gamma space).
  final List<double> diffuseColor;

  /// `Receive Shadow Intensity`, `Receive Shadows Doublesided`.
  final double receiveShadowsIntensity;
  final bool receiveShadowsDoublesided;

  /// `Render Brush Scale`, `… Near Detail Bias`, `… Far Detail Bias`,
  /// `… Force Enable`, `… Scale By Vertex`.
  final double brushScale, brushNearDetailBias, brushFarDetailBias;
  final bool brushForceEnable, brushScaleByVertex;

  /// `Render Mask Write`, `Render Mask Test` (enum values).
  final int maskWrite, maskTest;

  /// The Enlighten UV transform the scene's Enlighten data gives the mesh
  /// (scale xy, offset zw); identity without one.
  final List<double> enlightenUvTransform;

  /// `Render Global Scale` and `Render Axis Scale`.
  final double globalScale;
  final List<double> axisScale;

  /// From a mesh agent's keys; keys it lacks keep the defaults above (the
  /// render object's own initial values). The Enlighten UV transform is
  /// `Render Scene Enlighten Data`'s mUVTransform, which the draw copies
  /// into the block whether or not it binds a map (formats/s2/enlighten.md
  /// "Mesh draws").
  factory ObjectInputs.fromKeys(KeyValue keys) => ObjectInputs(
    alpha: keyFloat(keys, 'Render Constant Alpha', -1),
    alphaMultiply: keyFloat(keys, 'Render Constant Alpha Multiply', 1),
    materialTime: keyFloat(keys, 'Render Material Time', 0),
    rimBumpScale: keyFloat(keys, 'Render Rim Bump Scale', 0),
    diffuseColor: keyVector(keys, 'Render Diffuse Color', const [1, 1, 1, 1]),
    receiveShadowsIntensity: keyFloat(keys, 'Receive Shadow Intensity', 1),
    receiveShadowsDoublesided: keyBool(
      keys,
      'Receive Shadows Doublesided',
      false,
    ),
    brushScale: keyFloat(keys, 'Render Brush Scale', 0),
    brushNearDetailBias: keyFloat(keys, 'Render Brush Near Detail Bias', 0),
    brushFarDetailBias: keyFloat(keys, 'Render Brush Far Detail Bias', 0),
    brushForceEnable: keyBool(keys, 'Render Brush Force Enable', false),
    brushScaleByVertex: keyBool(keys, 'Render Brush Scale By Vertex', false),
    maskWrite: keyEnum(keys, 'Render Mask Write', 0),
    maskTest: keyEnum(keys, 'Render Mask Test', 0),
    enlightenUvTransform: _enlightenUv(keys('Render Scene Enlighten Data')),
    globalScale: keyFloat(keys, 'Render Global Scale', 1),
    axisScale: keyVector(keys, 'Render Axis Scale', const [1, 1, 1]),
  );

  /// sObjectAlpha: Constant Alpha × Multiply while Constant Alpha is set.
  /// [formats/s2/shaders.md]
  double get objectAlpha =>
      alpha >= 0 ? ucrt.r32(ucrt.r32(alphaMultiply) * ucrt.r32(alpha)) : 1;
}

List<double> _enlightenUv(Object? v) => switch (v) {
  // alloc: once per agent's keys
  {'mUVTransform': final List t} when t.length == 4 => [
    for (final x in t) ucrt.r32((x as num).toDouble()),
  ],
  _ => const [1, 1, 0, 0],
};

/// BufferObject for one mesh draw, member by member as the exe's fill
/// writes it from the draw's object block (formats/s2/shaders.md
/// "BufferObject"). [world] and [prevWorld] are the agent's world matrices
/// as Matrix4 storage (column-major, column vectors), which is the exe's
/// row-major row-vector layout; the render scale is applied in object space
/// first, as the exe does. sPrevWorldMatrix takes a world position to where
/// it was last frame ([prevWorldDelta]). Without reflection probes the
/// reflection rows stay identity and sReflectionIntensityShadow, never
/// initialised there, is left zero.
Uint8List bufferObject(
  Map<String, BufferMember> members,
  Float32List world,
  ObjectInputs o, {
  Float32List? prevWorld,
}) {
  final b = ConstantBlock(members);
  bufferObjectInto(b, world, o, prevWorld: prevWorld);
  return b.bytes;
}

/// [bufferObject] written into [b] (zeroed), without a list or a record
/// (perf: per moved agent a frame).
void bufferObjectInto(
  ConstantBlock b,
  Float32List world,
  ObjectInputs o, {
  Float32List? prevWorld,
}) {
  // In scratch, typed (perf: two matrices, two lists of boxed doubles and
  // six rows per moved agent a frame).
  final scale = _scale
    ..fillRange(0, 16, 0)
    ..[0] = ucrt.r32(o.globalScale * o.axisScale[0])
    ..[5] = ucrt.r32(o.globalScale * o.axisScale[1])
    ..[10] = ucrt.r32(o.globalScale * o.axisScale[2])
    ..[15] = 1;
  final w = _mulInto(scale, world, _world);
  final p = _prevWorldDeltaInto(world, prevWorld ?? world, _delta);
  for (var r = 0; r < 3; r++) {
    b.put4('sWorldMatrix', w[r], w[4 + r], w[8 + r], w[12 + r], element: r);
    b.put4('sPrevWorldMatrix', p[r], p[4 + r], p[8 + r], p[12 + r], element: r);
  }
  b.put('sObjectAlpha', o.objectAlpha);
  b.put('sObjectMaterialTime', o.materialTime);
  b.put(
    'sRecieveShadowsIntensity',
    o.receiveShadowsIntensity < 0 ? 0 : o.receiveShadowsIntensity,
  );
  b.put('sRecieveShadowsDoublesided', o.receiveShadowsDoublesided ? 1 : 0);
  b.put('sObjectBrushNearDetailBias', ucrt.r32(o.brushNearDetailBias * 10));
  b.put('sObjectBrushFarDetailBias', ucrt.r32(o.brushFarDetailBias * 10));
  var bs = ucrt.r32(o.brushScale * 0.5);
  if (bs < 0) bs = 0;
  if (bs - 0.5 >= 0) bs = 0.5;
  b.put('sObjectBrushScale', ucrt.r32(bs + (o.brushForceEnable ? 0.5 : 0)));
  b.put('sObjectBrushScaleByVertex', o.brushScaleByVertex ? 0 : 1);
  final dc = o.diffuseColor;
  b.put3(
    'sObjectDiffuseColor',
    ucrt.powf(ucrt.r32(dc[0]), _gamma),
    ucrt.powf(ucrt.r32(dc[1]), _gamma),
    ucrt.powf(ucrt.r32(dc[2]), _gamma),
  );
  b.put('sObjectRimBumpDepth', o.rimBumpScale);
  b.set('sObjectReflectionColor', const [0, 0, 0]);
  b.put('sObjectReflectionMipCount', 1);
  b.set('sEnlightenUVTransform', o.enlightenUvTransform);
  b.set('sReflectionMatrix0', const [1, 0, 0]);
  b.set('sReflectionMatrix1', const [0, 1, 0]);
  b.set('sReflectionMatrix2', const [0, 0, 1]);
  final masked = o.maskWrite == 1 && o.maskTest != 1;
  b
    ..putBits('sStencilRef', masked && o.maskTest == 2 ? 0x80 : 0)
    ..putBits('sStencilMask', masked ? 0x80 : 0xffffffff);
}

/// The stencil reference and mask a mesh draws with: 0x80 masked when it
/// writes the mask (`Render Mask Write` 1) and does not test it (`Render
/// Mask Test` ≠ 1), the reference 0x80 when the test is 2. Otherwise the
/// exe leaves the mask unset; the oracle shows all ones there.
/// [formats/s2/frame.md] [ORACLE2 ep201 Treasure Room Intro]
(int, int) meshStencil(int maskWrite, int maskTest) {
  if (maskWrite == 1 && maskTest != 1) return (maskTest == 2 ? 0x80 : 0, 0x80);
  return (0, 0xffffffff);
}

/// One mesh's entry in the scene's `Render Scene Lightmap Data`
/// (MeshSceneLightmapData::Entry) for the render quality.
class LightmapEntry {
  const LightmapEntry(this.scale, this.offset, this.page);
  final List<double> scale, offset;
  final int page;
}

/// BufferInstance for one batch: the lightmap's place in its atlas (offset
/// xy, scale zw) and page, each UV set's mesh transform (offset xy, scale
/// zw; identity when the mesh has none), the mesh's position decode
/// (scale, offset, w scale), sBatchLightmapIntensity and sAlphaRef. The page
/// index is the page × 3 (one slice per lightmap basis) and the intensity
/// 6 in every draw of the oracle capture; their sources in the exe are
/// open. [ORACLE2 ep201 Treasure Room Intro] [LOCAL draw_check]
Uint8List bufferInstance(
  Map<String, BufferMember> members,
  MeshStreams mesh, {
  LightmapEntry? lightmap,
  double lightmapIntensity = 6,
  double alphaRef = 0,
}) {
  final b = ConstantBlock(members);
  if (lightmap != null) {
    b.set('sLightmapTransform', [...lightmap.offset, ...lightmap.scale]);
  }
  for (var i = 0; i < 4; i++) {
    final t = mesh.uvTransforms[i];
    b.set(
      'sTexCoordTransform$i',
      t == null ? const [0, 0, 1, 1] : [t[2], t[3], t[0], t[1]],
    );
  }
  b.set('sMeshPositionScale', mesh.positionScale);
  b.put('sBatchLightmapIntensity', lightmapIntensity);
  b.set('sMeshPositionOffset', mesh.positionOffset);
  b.put('sAlphaRef', alphaRef);
  b.set('sMeshPositionWScale', mesh.positionWScale);
  b.put('sLightmapPageIndex', (lightmap?.page ?? 0) * 3.0);
  return b.bytes;
}

/// BufferMeshBatch for a shadow-pass draw: the batch's place among its
/// mesh's batches of the same kind (shadow batches in the shadow passes),
/// its first index and its triangle count, as unsigned integers; the
/// adjacency start stays 0. [ORACLE2 ep201 Treasure Room Intro]
Uint8List bufferMeshBatch(
  Map<String, BufferMember> members,
  int batchIndex,
  MeshBatch batch,
) {
  final b = ConstantBlock(members)
    ..setUint('sMeshBatchIndex', [batchIndex])
    ..setUint('sMeshBatchStartIndex', [batch.startIndex])
    ..setUint('sMeshBatchNumPrimitives', [batch.numIndices ~/ 3])
    ..setUint('sMeshBatchAdjacencyStartIndex', [0]);
  return b.bytes;
}

final _gamma = ucrt.f32FromBits(0x400ccccd);

/// a × b, row-major float32, as the exe multiplies its matrices.
/// [formats/s2/frame.md]
/// The matrix BufferObject's sPrevWorldMatrix holds: [world]'s inverse
/// times [prevWorld], the world the agent last drew with (its own when it
/// has not drawn), in the exe's row-vector order and without the render
/// scale (formats/s2/shaders.md "BufferObject"). The inverse is the rigid
/// one; still objects come out as the exe's, rotations bit for bit.
List<double> prevWorldDelta(List<double> world, List<double>? prevWorld) =>
    matrixMultiply(_rigidInverse(world), prevWorld ?? world);

/// [prevWorldDelta] of float32 matrices into [out], typed throughout.
Float64List _prevWorldDeltaInto(
  Float32List world,
  Float32List prev,
  Float64List out,
) {
  final inv = _inverse;
  for (var i = 0; i < 3; i++) {
    for (var j = 0; j < 3; j++) {
      inv[i * 4 + j] = world[j * 4 + i];
    }
    final x = ucrt.r32(world[12] * world[i * 4]);
    final y = ucrt.r32(world[13] * world[i * 4 + 1]);
    final z = ucrt.r32(world[14] * world[i * 4 + 2]);
    inv[12 + i] = -ucrt.r32(ucrt.r32(x + y) + z);
    inv[i * 4 + 3] = 0;
  }
  inv[15] = 1;
  final b = _prev;
  for (var i = 0; i < 16; i++) {
    b[i] = prev[i];
  }
  matrixMultiplyInto(inv, b, out);
  return out;
}

final _scale = Float32List(16), _world = Float32List(16);
final _inverse = Float64List(16), _prev = Float64List(16);
final _delta = Float64List(16);

/// The inverse of a rotation-and-translation [m] in memory order (row
/// vectors): the rotation's transpose and −(t · Rᵀ), each sum in float32.
List<double> _rigidInverse(List<double> m) {
  final o = List<double>.filled(16, 0);
  for (var i = 0; i < 3; i++) {
    for (var j = 0; j < 3; j++) {
      o[i * 4 + j] = m[j * 4 + i];
    }
    final x = ucrt.r32(m[12] * m[i * 4]);
    final y = ucrt.r32(m[13] * m[i * 4 + 1]);
    final z = ucrt.r32(m[14] * m[i * 4 + 2]);
    o[12 + i] = -ucrt.r32(ucrt.r32(x + y) + z);
  }
  o[15] = 1;
  return o;
}

Float32List _mulInto(Float32List a, Float32List b, Float32List o) {
  for (var i = 0; i < 4; i++) {
    for (var j = 0; j < 4; j++) {
      var s = ucrt.r32(a[i * 4] * b[j]);
      for (var k = 1; k < 4; k++) {
        s = ucrt.r32(s + ucrt.r32(a[i * 4 + k] * b[k * 4 + j]));
      }
      o[i * 4 + j] = s;
    }
  }
  return o;
}
