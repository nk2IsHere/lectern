// Minecraft2.exe's BufferObject, as the slice's buffers.glsl lays it out.
uniform BufferObject {
  vec4 sWorldMatrix[3];
  vec4 sPrevWorldMatrix[3];
  float sObjectAlpha;
  float sObjectMaterialTime;
  float sRecieveShadowsIntensity;
  float sRecieveShadowsDoublesided;
  float sObjectBrushNearDetailBias;
  float sObjectBrushFarDetailBias;
  float sObjectBrushScale;
  float sObjectBrushScaleByVertex;
  vec3 sObjectDiffuseColor;
  float sObjectRimBumpDepth;
  vec3 sObjectReflectionColor;
  float sObjectReflectionMipCount;
  vec4 sEnlightenUVTransform;
  vec3 sReflectionMatrix0;
  float sReflectionIntensityShadow;
  vec3 sReflectionMatrix1;
  vec3 sReflectionMatrix2;
  float pad0;
  int sStencilRef;
  int sStencilMask;
} Object;
