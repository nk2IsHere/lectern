#version 460 core
// The vertex stage of SceneForceLinearDepth of Minecraft2.exe for a material
// whose linear depth programs read the alpha of one texture at the first UV
// set and no value of the material. It passes the texture's coordinates
// through the instance's transform and the view depth over the far plane.
// The position takes the pre-Z pass's operations to the bit. A skinned mesh
// has its world position from the frame's skinning.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_instance.glsl"

// static SKINNED

#if !SKINNED
#include "bodies/buffer_object.glsl"
#endif
#if SKINNED
layout(location = 0) in vec3 vsi0_TEXCOORD7;
#else
layout(location = 0) in vec4 vsi0_POSITION0;
#endif
layout(location = 1) in vec2 vsi1_TEXCOORD0;
layout(location = 0) out vec4 uv; // TEXCOORD0
layout(location = 1) out vec4 depth; // TEXCOORD4

invariant gl_Position;

// A matrix row of three columns over v, in the shipped shaders' order of
// terms.
float onRow(vec3 v, vec4 r) {
  return fma(v.z, r.z, fma(v.y, r.y, v.x * r.x));
}

void main() {
#if SKINNED
  vec3 w = vsi0_TEXCOORD7;
#else
  vec4 p = vsi0_POSITION0;
  vec3 local = vec3(fma(p.x, Instance.sMeshPositionScale.x, p.w * Instance.sMeshPositionWScale.x),
                    fma(p.y, Instance.sMeshPositionScale.y, p.w * Instance.sMeshPositionWScale.y),
                    fma(p.z, Instance.sMeshPositionScale.z, p.w * Instance.sMeshPositionWScale.z)) +
               Instance.sMeshPositionOffset;
  vec3 w = vec3(onRow(local, Object.sWorldMatrix[0]) + Object.sWorldMatrix[0].w,
                onRow(local, Object.sWorldMatrix[1]) + Object.sWorldMatrix[1].w,
                onRow(local, Object.sWorldMatrix[2]) + Object.sWorldMatrix[2].w);
#endif
  uv = vec4(fma(vsi1_TEXCOORD0, Instance.sTexCoordTransform0.zw, Instance.sTexCoordTransform0.xy), 0.0, 0.0);
  float z = fma(1.0, Camera.sTransposeViewZ.w,
                fma(w.z, Camera.sTransposeViewZ.z, fma(w.y, Camera.sTransposeViewZ.y, w.x * Camera.sTransposeViewZ.x)));
  depth = vec4(0.0, 0.0, 0.0, min((1.0 / Camera.sCameraFar) * -z, 1.0));
  gl_Position = fma(vec4(w.z), Camera.sViewProjectionMatrix[2],
                    fma(vec4(w.x), Camera.sViewProjectionMatrix[0], w.y * Camera.sViewProjectionMatrix[1])) +
                Camera.sViewProjectionMatrix[3];
}
