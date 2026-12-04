#version 460 core
// vertex post/screen.vert
// FX_HBAOLowestQuality to FX_HBAOHighestQuality of Minecraft2.exe:
// horizon-based ambient occlusion, each tap scored by how far it rises over
// the surface. QUALITY 0 to 4 is lowest to highest, a number of directions
// of a number of steps. On a deinterleaved layer (DEINTERLEAVED) the jitter
// is the layer's and depth its own target. On the whole picture the jitter
// comes from the noise table and depth from the linear depth. The normal is
// the G-buffer's, or rebuilt from depth with RECONSTRUCT_NORMALS.
precision highp float;

// static DEINTERLEAVED
// static RECONSTRUCT_NORMALS
#include "bodies/post.glsl"
#include "bodies/buffer_hbao.glsl"

layout(constant_id = 0) const float QUALITY = 0.0; // values 0 1 2 3 4

#if DEINTERLEAVED
uniform texture2D Sampler_sPostInput0;
uniform texture2D Sampler_sPostInput1;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sPostInput0_S s0
#define Sampler_sPostInput1_S s1
#define DEPTH(uv) SAMPLE_LOD(Sampler_sPostInput0, uv)
#define STEP_TEXEL HBAO.sLayerRes_TexelSize.xy
#elif RECONSTRUCT_NORMALS
uniform texture2D Sampler_sLinearDepthMap;
uniform texture2D Sampler_sNoiseLUT;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sLinearDepthMap_S s0
#define Sampler_sNoiseLUT_S s1
#else
uniform texture2D Sampler_sLinearDepthMap;
uniform texture2D Sampler_sPostInput1;
uniform texture2D Sampler_sNoiseLUT;
uniform sampler s0;
uniform sampler s1;
uniform sampler s2;
#define Sampler_sLinearDepthMap_S s0
#define Sampler_sPostInput1_S s1
#define Sampler_sNoiseLUT_S s2
#endif
#if !DEINTERLEAVED
#define DEPTH(uv) SAMPLE(Sampler_sLinearDepthMap, uv)
#define STEP_TEXEL HBAO.sFullRes_TexelSize.xy
#endif

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// The directions' rotations, as the shipped shaders' constants have them.
const vec2 TURN3[3] = vec2[3](vec2(1.0, 0.0), vec2(-0.49999902, 0.866026), vec2(-0.50000197, -0.86602426));
const vec2 TURN4[4] = vec2[4](vec2(1.0, 0.0), vec2(7.9075363e-7, 1.0), vec2(-1.0, 0.0000015815073),
                              vec2(-0.000002372261, -1.0));
const vec2 TURN6[6] = vec2[6](
  vec2(1.0, 0.0), vec2(0.5000005, 0.86602515), vec2(-0.49999902, 0.866026),
  vec2(-1.0, 0.0000015815073), vec2(-0.50000197, -0.86602426), vec2(0.49999744, -0.8660269));
const vec2 TURN8[8] = vec2[8](
  vec2(1.0, 0.0), vec2(0.70710707, 0.70710653), vec2(7.9075363e-7, 1.0), vec2(-0.70710593, 0.7071076),
  vec2(-1.0, 0.0000015815073), vec2(-0.7071082, -0.7071054), vec2(-0.000002372261, -1.0),
  vec2(0.707105, -0.70710856));

int directions() {
  return QUALITY == 0.0 ? 3 : QUALITY == 1.0 ? 4 : QUALITY == 2.0 ? 6 : 8;
}

int steps() {
  return QUALITY == 0.0 ? 2 : QUALITY == 1.0 ? 3 : QUALITY == 4.0 ? 6 : 4;
}

vec2 turn(int d) {
  int n = directions();
  return n == 3 ? TURN3[d] : n == 4 ? TURN4[d] : n == 6 ? TURN6[d] : TURN8[d];
}

vec3 viewPosition(vec2 uv, float depth) {
  return vec3(fma(uv, HBAO.sUVToView.xy, HBAO.sUVToView.zw) * depth, depth);
}

float depthAt(vec2 uv) { return DEPTH(uv * HBAO.sTargetScale.xy).x * HBAO.sHBAODepthRange; }

float lengthSquared(vec3 v) { return fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)); }

#if RECONSTRUCT_NORMALS && !DEINTERLEAVED
// The cross of the shorter horizontal and shorter vertical step to a
// neighbour. The deinterleaved form reads them rebuilt by its split.
vec3 surfaceNormal(vec2 uv, vec3 centre) {
  vec2 texel = HBAO.sFullRes_TexelSize.xy;
  vec2 r = uv + vec2(texel.x, 0.0), l = uv + vec2(-texel.x, 0.0);
  vec2 u = uv + vec2(0.0, texel.y), d = uv + vec2(0.0, -texel.y);
  vec3 right = viewPosition(r, depthAt(r)) - centre, left = centre - viewPosition(l, depthAt(l));
  vec3 up = viewPosition(u, depthAt(u)) - centre, down = centre - viewPosition(d, depthAt(d));
  vec3 a = lengthSquared(right) < lengthSquared(left) ? right : left;
  vec3 b = lengthSquared(up) < lengthSquared(down) ? up : down;
  vec3 n = fma(a.yzx, b.zxy, -(a.zxy * b.yzx));
  return inversesqrt(lengthSquared(n)) * n;
}
#else
vec3 surfaceNormal(vec2 uv, vec3 centre) {
  vec2 n = fma(SAMPLE(Sampler_sPostInput1, uv).xy, vec2(4.0), vec2(-2.0));
  float s = fma(n.y, n.y, n.x * n.x);
  return vec3(sqrt(max(fma(-s, 0.25, 1.0), 0.0)) * n, -fma(-s, 0.5, 1.0));
}
#endif

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  float raw = DEPTH(uv * HBAO.sTargetScale.xy).x;
  float depth = raw * HBAO.sHBAODepthRange;
  vec3 centre = viewPosition(uv, depth);
  vec3 normal = surfaceNormal(uv, centre);
#if DEINTERLEAVED
  vec3 jitter = HBAO.sJitter.xyz;
#else
  vec3 jitter = textureLod(sampler2D(Sampler_sNoiseLUT, Sampler_sNoiseLUT_S), gl_FragCoord.xy / HBAO.sNoiseTexSize, 0.0).xyz;
#endif
  int dirs = directions(), n = steps();
  float radius = min(HBAO.sRadius / depth, HBAO.sMaxRadiusPixels);
  float stride = radius * (1.0 / float(n + 1));
  float first = fma(jitter.z, stride, 1.0);

  float occlusion = 0.0;
  for (int d = 0; d < dirs; d++) {
    vec2 t = turn(d);
    vec2 dir = vec2(fma(jitter.x, t.x, -(jitter.y * t.y)), fma(jitter.x, t.y, jitter.y * t.x));
    float along = first;
    for (int s = 0; s < n; s++) {
      vec2 at = fma(roundEven(along * dir), STEP_TEXEL, uv);
      vec3 v = viewPosition(at, depthAt(at)) - centre;
      float d2 = lengthSquared(v);
      float falloff = clamp(fma(d2, HBAO.sNegInvRadius2, 1.0), 0.0, 1.0);
      occlusion = fma(clamp(fma(dot(normal, v), inversesqrt(d2), -HBAO.sAngleBias), 0.0, 1.0), falloff, occlusion);
      along = fma(radius, 1.0 / float(n + 1), along);
    }
  }

  float visible = clamp(fma(-(occlusion * (HBAO.sIntensity * HBAO.sAOmultiplier)), 1.0 / float(dirs * n), 1.0), 0.0, 1.0);
  float fadeStart = HBAO.sMaxDistance - HBAO.sDistanceFalloff;
  float fade = clamp(fma(raw, HBAO.sHBAODepthRange, -fadeStart) / (HBAO.sMaxDistance - fadeStart), 0.0, 1.0);
  float packed = clamp(1.0 / HBAO.sProjectionParams.z * depth, 0.0, 1.0);
  vec2 parts = fract(packed * vec2(1.0, 255.0));
  vec4 result = vec4(fma(-parts.y, 0.003921569, parts.x), parts.y, 1.0, fma(fade, 1.0 - visible, visible));
  OUT(o0, HBAO.sMaxDistance < depth ? vec4(1.0) : result);
}
