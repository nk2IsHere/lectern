import 'package:prismarine_frame/prismarine_frame.dart';

/// The object row of our renderer's GPU scene, one per drawn agent. Its
/// members are S2's BufferObject member for member (effects/buffers.glsl;
/// formats/s2/shaders.md "BufferObject"), so the effects' pulled form reads
/// `Object.<member>` from this row unchanged; the renderer's fields follow
/// (objectRowFields), with the agent's render object's union box
/// (formats/s2/frame.md "Which batches draw": the exe culls an agent's
/// render object as a whole).
final objectRow = objectRowOf(const [
  RowField('sWorldMatrix', FieldType.rows3x4),
  RowField('sPrevWorldMatrix', FieldType.rows3x4),
  RowField('sObjectAlpha', FieldType.float),
  RowField('sObjectMaterialTime', FieldType.float),
  RowField('sRecieveShadowsIntensity', FieldType.float),
  RowField('sRecieveShadowsDoublesided', FieldType.float),
  RowField('sObjectBrushNearDetailBias', FieldType.float),
  RowField('sObjectBrushFarDetailBias', FieldType.float),
  RowField('sObjectBrushScale', FieldType.float),
  RowField('sObjectBrushScaleByVertex', FieldType.float),
  RowField('sObjectDiffuseColor', FieldType.vec3),
  RowField('sObjectRimBumpDepth', FieldType.float),
  RowField('sObjectReflectionColor', FieldType.vec3),
  RowField('sObjectReflectionMipCount', FieldType.float),
  RowField('sEnlightenUVTransform', FieldType.vec4),
  RowField('sReflectionMatrix0', FieldType.vec3),
  RowField('sReflectionIntensityShadow', FieldType.float),
  RowField('sReflectionMatrix1', FieldType.vec3),
  RowField('sReflectionMatrix2', FieldType.vec3),
  RowField('pad0', FieldType.float),
  RowField('sStencilRef', FieldType.sint),
  RowField('sStencilMask', FieldType.sint),
]);

/// The instance row, one per (agent, mesh batch). Its members are S2's
/// BufferInstance member for member (effects/buffers.glsl), read as
/// `Instance.<member>` by the pulled effects; the position decode members
/// stay at identity, as the cooked pools hold the editable form's float
/// positions. The renderer's fields follow (instanceRowFields).
final instanceRow = instanceRowOf(const [
  RowField('sLightmapTransform', FieldType.vec4),
  RowField('sTexCoordTransform0', FieldType.vec4),
  RowField('sTexCoordTransform1', FieldType.vec4),
  RowField('sTexCoordTransform2', FieldType.vec4),
  RowField('sTexCoordTransform3', FieldType.vec4),
  RowField('sMeshPositionScale', FieldType.vec3),
  RowField('sBatchLightmapIntensity', FieldType.float),
  RowField('sMeshPositionOffset', FieldType.vec3),
  RowField('sAlphaRef', FieldType.float),
  RowField('sMeshPositionWScale', FieldType.vec3),
  RowField('sLightmapPageIndex', FieldType.float),
]);

/// The object row of S1's pulled draws, the members of the draw's
/// `S1Object` block in its order, flutter_scene's instance attributes. The
/// renderer's fields follow (objectRowFields). S1's effects read the row
/// with mcsm_look_scene's `bodies/scene/pulled_rows.glsl`. S1's batches have
/// no sphere, which the culling stage does not read.
final ttObjectRow = objectRowOf(const [
  RowField('model_transform_0', FieldType.vec4),
  RowField('model_transform_1', FieldType.vec4),
  RowField('model_transform_2', FieldType.vec4),
  RowField('model_transform_3', FieldType.vec4),
  RowField('instance_color', FieldType.vec4),
]);

/// S1's material textures in the order of their layer slots, as S1's
/// effects and the runner's layout for S1 read them.
const ttMaterialTextures = [
  'diffuse_map',
  'light_map',
  'emissive_map',
  'aux_map',
];
