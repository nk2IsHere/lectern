#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The vertex stage of Particle of Minecraft2.exe. Each particle is four
// corners of a quad around its centre. A billboard turns the quad to the
// view, and with FACING along its direction. A 3D-facing or 3D-rotated
// particle places it in the world. The sheet frame picks the sprite's cell
// and height fog fades it. A soft particle carries its screen position and
// depth. A lit one sums the clustered environment lights and the ambient
// term at its corner. Every input, block and texture is declared in every
// form, and the inputs that a form does not read take any stream.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/buffer_particle.glsl"
#include "bodies/buffer_light_env.glsl"
#include "bodies/buffer_light_ambient.glsl"
#include "bodies/buffer_light_env_data_high.glsl"

layout(constant_id = 0) const float FACING = 0.0;
layout(constant_id = 1) const float FACING_3D = 0.0;
layout(constant_id = 2) const float ROTATION_3D = 0.0;
layout(constant_id = 3) const float ROTATION_3D_TEXTURE = 0.0;
layout(constant_id = 4) const float SMOOTH_ANIMATION = 0.0;
layout(constant_id = 5) const float SOFT_DEPTH_TEST = 0.0;
// The strips' own u coordinate in TEXCOORD1.
layout(constant_id = 6) const float TEXCOORD = 0.0;
layout(constant_id = 7) const float VERTEX_TEXTURE = 0.0;
layout(constant_id = 8) const float ENV_LIGHTING = 0.0;

uniform texture2D Sampler_sParticlePositionMap;
uniform texture2D Sampler_sParticleOrientationMap;
uniform texture2D Sampler_sParticleColorMap;
uniform texture2D Sampler_sParticleRotation3DMap;
uniform utexture3D Sampler_sLightGrid;
uniform textureBuffer sLightEnvDepthParameters;
uniform sampler s0;
uniform sampler s1;
uniform sampler s2;
uniform sampler s3;
#define Sampler_sParticlePositionMap_S s0
#define Sampler_sParticleOrientationMap_S s1
#define Sampler_sParticleColorMap_S s2
#define Sampler_sParticleRotation3DMap_S s3
#define MAP(name) textureLod(sampler2D(name, name##_S), vsi3_COLOR1.xy, 0.0)

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec4 vsi1_TANGENT0;
layout(location = 2) in vec4 vsi2_COLOR0;
layout(location = 3) in vec4 vsi3_COLOR1;
layout(location = 4) in vec4 vsi4_NORMAL0;
layout(location = 5) in vec4 vsi5_NORMAL1;
layout(location = 6) in vec2 vsi6_TEXCOORD0;
layout(location = 7) in float vsi7_TEXCOORD1;
layout(location = 8) in float vsi8_TEXCOORD2;

invariant gl_Position;
layout(location = 0) out vec4 colour; // TEXCOORD0
layout(location = 1) out vec4 sheet; // TEXCOORD1
layout(location = 2) out vec4 nextSheet; // TEXCOORD2
layout(location = 3) out vec4 soft; // TEXCOORD5

// A 3D-facing or 3D-rotated particle is placed in the world.
bool worldSpace() {
  return FEATURE(FACING_3D) || FEATURE(ROTATION_3D);
}

// A billboard that turns along its direction. 3D facing takes the place of
// facing, as the shipped shaders have it.
bool facing() {
  return FEATURE(FACING) && !FEATURE(FACING_3D);
}

// A 3D rotation turns the quad by its quaternion only without facing.
// A 2D-facing one there turns in the view with its corner unpivoted, as
// the shipped shaders have it.
bool rotated3d() {
  return FEATURE(ROTATION_3D) && !FEATURE(FACING) && !FEATURE(FACING_3D);
}

// A row of a stored matrix applied to a point, in the shaders' own order.
float rowDot(vec3 p, vec4 r) { return fma(p.z, r.z, fma(p.y, r.y, p.x * r.x)); }

vec3 objectPoint(vec3 p) {
  return vec3(rowDot(p, Object.sWorldMatrix[0]) + Object.sWorldMatrix[0].w,
              rowDot(p, Object.sWorldMatrix[1]) + Object.sWorldMatrix[1].w,
              rowDot(p, Object.sWorldMatrix[2]) + Object.sWorldMatrix[2].w);
}

vec3 objectVector(vec3 v) {
  return vec3(rowDot(v, Object.sWorldMatrix[0]), rowDot(v, Object.sWorldMatrix[1]),
              rowDot(v, Object.sWorldMatrix[2]));
}

// m[0..2] by a point's x, y, z, as the shaders sum them.
vec3 linear3(vec3 p, mat4 m) {
  return fma(p.zzz, m[2].xyz, fma(p.xxx, m[0].xyz, p.yyy * m[1].xyz));
}

vec4 clipOf(vec3 view) {
  mat4 p = Camera.sProjectionMatrix;
  return fma(view.zzzz, p[2], fma(view.xxxx, p[0], view.yyyy * p[1])) + p[3];
}

float lengthSquared(vec3 v) { return fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)); }

// The cell of a sprite sheet that a frame shows.
vec2 sheetCell(float frame) {
  float f = frame / Particle.sTextureSheetParams.x;
  float column = f >= -f ? fract(abs(f)) : -fract(abs(f));
  return vec2(floor(column * Particle.sTextureSheetParams.x), floor(f));
}

// The corner's place in the cell of [frame].
vec2 sheetUv(float frame) {
  vec2 corner = vsi6_TEXCOORD0;
  vec2 at = FEATURE(TEXCOORD)
      ? vec2(vsi7_TEXCOORD1, fma(corner.y, -0.5, 0.5)) + sheetCell(frame)
      : fma(corner + vec2(1.0, -1.0), vec2(0.5, -0.5), sheetCell(frame));
  return (vec2(1.0) / Particle.sTextureSheetParams.xy) * at;
}

// The corner's offset from the centre in the particle's own plane. The
// corner is scaled by the tangent's 2×2 and pushed out by its pivot, and
// with vertex textures by the orientation map's 2×2.
vec2 cornerOffset() {
  vec4 corner = vsi6_TEXCOORD0.xxyy;
  vec4 c = worldSpace()
      ? vsi1_TANGENT0 * corner
      : fma(abs(corner), Particle.sParticlePivotParams.xxyy, corner) * vsi1_TANGENT0;
  if (FEATURE(VERTEX_TEXTURE)) c = (c.zzww + c.xxyy) * MAP(Sampler_sParticleOrientationMap);
  vec2 o = c.zw + c.xy;
  if (worldSpace() && !facing()) o = fma(abs(o), Particle.sParticlePivotParams, o);
  return o;
}

// v turned by the quaternion q.
vec3 rotate(vec4 q, vec3 v) {
  vec3 t = fma(q.yzx, v.zxy, -(v.yzx * q.zxy));
  t = t + t;
  vec3 turned = fma(q.www, t, v);
  return turned + fma(q.yzx, t.zxy, -(t.yzx * q.zxy));
}

// The corner turned in the view plane along the particle's direction and
// stretched by its speed.
vec2 facing2d(vec2 c) {
  vec3 dir = linear3(objectVector(vsi4_NORMAL0.xyz), Camera.sViewMatrix);
  float d2 = lengthSquared(dir);
  float inv = inversesqrt(d2);
  vec2 d = inv * dir.xy;
  float s = fma(vsi4_NORMAL0.w, d2 * inv, 1.0) * c.y;
  return vec2(fma(c.x, d.y, d.x * s), fma(s, d.y, -(d.x * c.x)));
}

// Along the particle's direction, stretched by its speed, and across the
// view at its side.
vec3 facing3d(vec3 world, vec2 c) {
  vec3 toCamera = Camera.sCameraPosition - world;
  toCamera = inversesqrt(lengthSquared(toCamera)) * toCamera;
  vec3 axis = objectVector(vsi4_NORMAL0.xyz);
  float a2 = lengthSquared(axis);
  float stretch = fma(sqrt(a2), vsi4_NORMAL0.w, 1.0);
  axis = inversesqrt(a2) * axis;
  vec3 side = fma(axis.yzx, toCamera.zxy, -(toCamera.yzx * axis.zxy));
  side = inversesqrt(lengthSquared(side)) * side;
  return fma(axis, vec3(stretch * c.x), side * c.y);
}

float fogAmount(vec3 toPoint) {
  float h = min(max(toPoint.y * LightEnv.sLightEnvFogHeightFalloff, -127.0), 127.0);
  float density = abs(h) > 0.000001
      ? ((1.0 - exp2(-h)) / h) * LightEnv.sLightEnvFogDensity
      : LightEnv.sLightEnvFogDensity;
  float d2 = lengthSquared(toPoint);
  float beyond = max(fma(d2, inversesqrt(d2), -LightEnv.sLightEnvFogStartDistance), 0.0);
  return max(exp2(beyond * -density), LightEnv.sLightEnvFogMinOpacity);
}

// The clip position's place in the viewport, from 0 to 1.
vec2 screenOf(vec4 clip) {
  vec3 h = clip.xyw * 0.5;
  vec2 a = h.zz + h.xy;
  vec2 b = vec2(a.x, clip.w - a.y);
  return fma(b, Camera.sViewport.xy, clip.ww * Camera.sViewport.zw) / clip.ww;
}

float lo16(uint v) { return unpackHalf2x16(v).x; }
float hi16(uint v) { return unpackHalf2x16(v >> 16).x; }

// One clustered environment light at a point with its radius falloff, a
// spot's cone, its colour squared and its intensity. Particles have no
// normal.
vec3 environmentLight(int i, vec3 position) {
  uvec4 head = LightEnvDataHigh.sLightEnvPositionData[i];
  float invRadius = lo16(head.w);
  vec3 toLight = uintBitsToFloat(head.xyz) - position;
  float d2 = lengthSquared(toLight);
  if (!(d2 * (abs(invRadius) * abs(invRadius)) < 1.0)) return vec3(0.0);
  float rd = inversesqrt(d2);
  float distance = rd * d2;
  vec3 L = toLight * rd;
  float cone = 1.0;
  if (invRadius < 0.0) {
    uvec4 dir = LightEnvDataHigh.sLightEnvDirectionData[i];
    vec3 axis = uintBitsToFloat(dir.xyz);
    float along = fma(-L.z, axis.z, fma(-L.y, axis.y, -L.x * axis.x));
    float c = clamp(hi16(dir.w) * (along - lo16(dir.w)), 0.0, 1.0);
    cone = c * c;
  }
  if (!(cone > 0.0)) return vec3(0.0);
  float falloff = exp2(log2(1.0 - min(abs(invRadius) * distance, 1.0)) * hi16(head.w)) * cone;
  uvec4 c = LightEnvDataHigh.sLightEnvColorData[i];
  vec3 colour = vec3(float(c.x & 0xffu) * 0.003921569, vec2(float((c.x >> 8) & 0xffu),
                     float((c.x >> 16) & 0xffu)) * vec2(0.003921569));
  return colour * colour * (lo16(c.z) * falloff);
}

// The ambient term's non-linear fit for one channel, toward +z.
float ambientChannel(vec4 sh) {
  float r1 = fma(sh.w, sh.w, fma(sh.z, sh.z, sh.y * sh.y));
  float rs = inversesqrt(max(r1, 0.0001));
  float q = fma(rs * sh.w, 0.5, 0.5);
  float ratio = (r1 * rs) / max(sh.x, 0.0001);
  float fit = (1.0 - ratio) / (ratio + 1.0);
  vec2 e = fma(vec2(ratio), vec2(2.0), vec2(1.0, 2.0));
  float qp = exp2(log2(max(q, 0.0001)) * e.x);
  float v = fma(fit, fma(-e.y, qp, 1.0), qp * e.y) * sh.x;
  return r1 != 0.0 ? v : sh.x;
}

// The lights at a point whose view depth over the far plane is [depth] and
// whose screen position is [screen].
vec3 lightAt(vec3 position, vec2 screen, float depth) {
  ivec2 pixel = ivec2(clamp(screen, 0.0, 1.0) * vec2(Camera.sViewportInt.xy));
  vec2 params = texelFetch(sLightEnvDepthParameters, 0).xy;
  float slice = min(max(fma(log2(depth), params.x, params.y), 0.0), 16.0);
  uvec4 mask = texelFetch(Sampler_sLightGrid, ivec3(pixel >> 5, int(slice)), 0)
      & LightEnv.sLightEnvValidLightMask;
  vec3 sum = vec3(0.0);
  for (int word = 0; word < 4; word++) {
    uint bits = mask[word];
    while (bits != 0u) {
      int bit = findLSB(bits);
      bits &= ~(1u << uint(bit));
      sum += environmentLight(bit + word * 32, position);
    }
  }
  vec3 ambient = max(vec3(ambientChannel(LightAmbient.sLightAmbientSHR),
                          ambientChannel(LightAmbient.sLightAmbientSHG),
                          ambientChannel(LightAmbient.sLightAmbientSHB)), vec3(0.0));
  return fma(ambient, vec3(LightEnv.sLightEnvEnlightenIntensity), sum);
}

void main() {
  vec3 centre = vsi0_POSITION0.xyz;
  if (FEATURE(VERTEX_TEXTURE)) centre = MAP(Sampler_sParticlePositionMap).xyz + vsi0_POSITION0.xyz;
  vec2 uv = sheetUv(floor(vsi3_COLOR1.z));
  vec2 c = cornerOffset();

  vec3 world, view;
  if (worldSpace()) {
    world = objectPoint(centre);
    if (FEATURE(FACING_3D)) {
      world = world + facing3d(world, c);
    } else if (rotated3d()) {
      vec3 offset = rotate(vsi5_NORMAL1, vec3(c, 0.0));
      if (FEATURE(ROTATION_3D_TEXTURE)) {
        vec4 q = MAP(Sampler_sParticleRotation3DMap);
        q = inversesqrt(fma(q.w, q.w, fma(q.z, q.z, fma(q.y, q.y, q.x * q.x)))) * q;
        offset = rotate(q, offset);
      }
      world = world + offset;
    }
    view = linear3(world, Camera.sViewMatrix) + Camera.sViewMatrix[3].xyz;
    // With 3D rotation the 2D-facing offset is the corner's own, unpivoted,
    // and fog and light stay at the centre.
    if (facing()) view.xy = view.xy + facing2d(c);
  } else {
    view = linear3(objectPoint(centre), Camera.sViewMatrix) + Camera.sViewMatrix[3].xyz;
    if (facing()) c = facing2d(c);
    view.xy = view.xy + c;
  }
  // Back to the world from the view for fog and light, as the shaders do
  // without 3D rotation.
  if (!FEATURE(ROTATION_3D)) world = linear3(view, Camera.sInvViewMatrix) + Camera.sInvViewMatrix[3].xyz;

  vec4 clip = clipOf(view);
  float depth = (1.0 / Camera.sCameraFar) * -view.z;
  vec4 lit = vsi2_COLOR0;
  if (FEATURE(ENV_LIGHTING)) {
    vec3 light = lightAt(world, screenOf(clip), depth);
    lit = vec4(fma(vec3(vsi8_TEXCOORD2), light - 1.0, vec3(1.0)) * vsi2_COLOR0.rgb, vsi2_COLOR0.a);
  }
  lit = lit + lit;
  if (FEATURE(VERTEX_TEXTURE)) lit = lit * MAP(Sampler_sParticleColorMap);
  colour = lit;
  sheet = vec4(uv, vsi0_POSITION0.w, fogAmount(world - Camera.sCameraPosition));
  nextSheet = vec4(0.0);
  soft = vec4(0.0);
  if (FEATURE(SMOOTH_ANIMATION)) nextSheet = vec4(sheetUv(vsi3_COLOR1.w), fract(vsi3_COLOR1.z), 0.0);
  // A soft particle's depth and its screen position. One with 3D rotation,
  // even facing, finds the position from the window position, and its
  // depth goes with the next frame's cell where it has one.
  if (FEATURE(SOFT_DEPTH_TEST)) {
    if (!FEATURE(ROTATION_3D)) {
      soft = vec4(screenOf(clip), depth, 0.0);
    } else if (FEATURE(SMOOTH_ANIMATION)) {
      nextSheet.w = depth;
    } else {
      soft = vec4(depth, 0.0, 0.0, 0.0);
    }
  }
  gl_Position = clip;
}
