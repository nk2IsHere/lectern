import 'row_layout.dart';

/// One per drawn agent: what S2's BufferObject carries (formats/s2/
/// shaders.md "BufferObject"), plus the agent's light set and its render
/// object's union box (formats/s2/frame.md "Which batches draw": the exe
/// culls an agent's render object as a whole).
final objectRow = RowLayout('ObjectRow', const [
  RowField('world', FieldType.rows3x4),
  RowField('prevWorld', FieldType.rows3x4),
  RowField('diffuseColor', FieldType.vec3),
  RowField('objectAlpha', FieldType.float),
  RowField('materialTime', FieldType.float),
  RowField('rimBumpDepth', FieldType.float),
  RowField('receiveShadowsIntensity', FieldType.float),
  RowField('receiveShadowsDoublesided', FieldType.float),
  RowField('brushScale', FieldType.float),
  RowField('brushNearDetailBias', FieldType.float),
  RowField('brushFarDetailBias', FieldType.float),
  RowField('brushScaleByVertex', FieldType.float),
  RowField('enlightenUvTransform', FieldType.vec4),
  RowField('stencilRef', FieldType.uint),
  RowField('stencilMask', FieldType.uint),
  RowField('lightSet', FieldType.uint),
  RowField('flags', FieldType.uint),
  RowField('boundsMin', FieldType.vec3),
  RowField('boundsMax', FieldType.vec3),
]);

/// Object flags ([objectRow] `flags`).
abstract final class ObjectFlags {
  /// `Render Cull` off: never culled (formats/s2/frame.md).
  static const noCull = 1 << 0;

  /// Deformable (skinned): its batches skip the batch-sphere test.
  static const deformable = 1 << 1;

  /// Shown this frame (`Runtime: Visible` and its scene shown).
  static const visible = 1 << 2;

  /// Casts shadows (`Render Shadow Cast` style keys resolved by the feed).
  static const castsShadow = 1 << 3;
}

/// One per (agent, mesh batch): which object it belongs to, the material
/// row it shades with, its pipeline bucket, where its triangles are in the
/// cooked pool, and what S2's BufferInstance carries (lightmap place, UV
/// set transforms, alpha reference).
final instanceRow = RowLayout('InstanceRow', const [
  RowField('object', FieldType.uint),
  RowField('material', FieldType.uint),
  RowField('bucket', FieldType.uint),
  RowField('flags', FieldType.uint),
  RowField('firstIndex', FieldType.uint),
  RowField('indexCount', FieldType.uint),
  RowField('baseVertex', FieldType.uint),
  RowField('skinOutput', FieldType.uint),
  RowField('lightmapTransform', FieldType.vec4),
  RowField('lightmapPage', FieldType.float),
  RowField('lightmapIntensity', FieldType.float),
  RowField('alphaRef', FieldType.float),
  RowField('uvTransform0', FieldType.vec4),
  RowField('uvTransform1', FieldType.vec4),
  RowField('uvTransform2', FieldType.vec4),
  RowField('sphere', FieldType.vec4),
]);

/// Instance flags ([instanceRow] `flags`): which pass kinds draw it.
abstract final class InstanceFlags {
  static const gBuffer = 1 << 0;
  static const main = 1 << 1;
  static const shadow = 1 << 2;

  /// Alpha-blended: drawn in its own sorted run, not a bucket's.
  static const blended = 1 << 3;
}
