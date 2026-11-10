// Particles' vertices: each particle is four corners of a quad around its
// centre. A billboard turns the quad to the view (and, facing, along its
// direction); a 3D-facing or 3D-rotated particle places it in the world. The
// sheet frame picks the sprite's cell, height fog fades it, a soft particle
// carries its screen position and depth, and a lit one sums the clustered
// environment lights and the ambient term at its corner.
// Features: ENV_LIGHTING ALPHA_TEST VAR_OUTPUT_DEPTH SOFT_DEPTH_TEST PARTICLE_FACING PARTICLE_FACING_3D PARTICLE_SMOOTH_ANIMATION PARTICLE_VERTEX_TEXTURE PARTICLE_ROTATION_3D PARTICLE_ROTATION_3D_TEXTURE PARTICLE_TEXCOORD
// 3D rotation places a particle in the world: turned by its quaternion, or
// facing in 3D along its direction; a 2D-facing one there turns in the view
// with its corner unpivoted, as the shipped shaders have it.
#if defined(PARTICLE_ROTATION_3D) && !defined(PARTICLE_FACING) && !defined(PARTICLE_FACING_3D)
#define ROTATED_3D
#endif
#if defined(PARTICLE_FACING_3D) || defined(PARTICLE_ROTATION_3D)
#define WORLD_SPACE
#endif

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

// The cell of a sprite sheet a frame shows, the corner's place in it.
vec2 sheetCell(float frame) {
  float f = frame / Particle.sTextureSheetParams.x;
  float column = f >= -f ? fract(abs(f)) : -fract(abs(f));
  return vec2(floor(column * Particle.sTextureSheetParams.x), floor(f));
}

vec2 sheetUv(float frame) {
  vec2 corner = IN_TEXCOORD0.xy;
#ifdef PARTICLE_TEXCOORD
  vec2 at = vec2(IN_TEXCOORD1, fma(corner.y, -0.5, 0.5)) + sheetCell(frame);
#else
  vec2 at = fma(corner + vec2(1.0, -1.0), vec2(0.5, -0.5), sheetCell(frame));
#endif
  return (vec2(1.0) / Particle.sTextureSheetParams.xy) * at;
}

// The corner's offset from the centre in the particle's own plane: the
// corner scaled by the tangent's 2×2, its pivot pushing it out, and with
// vertex textures the orientation map's 2×2.
vec2 cornerOffset() {
  vec4 corner = IN_TEXCOORD0.xxyy;
#ifdef WORLD_SPACE
  vec4 c = IN_TANGENT0 * corner;
#else
  vec4 c = fma(abs(corner), Particle.sParticlePivotParams.xxyy, corner) * IN_TANGENT0;
#endif
#ifdef PARTICLE_VERTEX_TEXTURE
  c = (c.zzww + c.xxyy) * textureLod(sampler2D(Sampler_sParticleOrientationMap, Sampler_sParticleOrientationMap_S), IN_COLOR1.xy, 0.0);
#endif
  vec2 o = c.zw + c.xy;
#if defined(WORLD_SPACE) && !defined(PARTICLE_FACING)
  o = fma(abs(o), Particle.sParticlePivotParams, o);
#endif
  return o;
}

// v turned by the quaternion q.
vec3 rotate(vec4 q, vec3 v) {
  vec3 t = fma(q.yzx, v.zxy, -(v.yzx * q.zxy));
  t = t + t;
  vec3 turned = fma(q.www, t, v);
  return turned + fma(q.yzx, t.zxy, -(t.yzx * q.zxy));
}

#ifdef PARTICLE_FACING
// The corner turned in the view plane along the particle's direction and
// stretched by its speed.
vec2 facing2d(vec2 c) {
  vec3 dir = linear3(objectVector(IN_NORMAL0.xyz), Camera.sViewMatrix);
  float d2 = lengthSquared(dir);
  float inv = inversesqrt(d2);
  vec2 d = inv * dir.xy;
  float s = fma(IN_NORMAL0.w, d2 * inv, 1.0) * c.y;
  return vec2(fma(c.x, d.y, d.x * s), fma(s, d.y, -(d.x * c.x)));
}
#endif

#ifdef PARTICLE_FACING_3D
// Along the particle's direction, stretched by its speed, and across the
// view at its side.
vec3 facing3d(vec3 world, vec2 c) {
  vec3 toCamera = Camera.sCameraPosition - world;
  toCamera = inversesqrt(lengthSquared(toCamera)) * toCamera;
  vec3 axis = objectVector(IN_NORMAL0.xyz);
  float a2 = lengthSquared(axis);
  float stretch = fma(sqrt(a2), IN_NORMAL0.w, 1.0);
  axis = inversesqrt(a2) * axis;
  vec3 side = fma(axis.yzx, toCamera.zxy, -(toCamera.yzx * axis.zxy));
  side = inversesqrt(lengthSquared(side)) * side;
  return fma(axis, vec3(stretch * c.x), side * c.y);
}
#endif

float fogAmount(vec3 toPoint) {
  float h = min(max(toPoint.y * LightEnv.sLightEnvFogHeightFalloff, -127.0), 127.0);
  float density = abs(h) > 0.000001
      ? ((1.0 - exp2(-h)) / h) * LightEnv.sLightEnvFogDensity
      : LightEnv.sLightEnvFogDensity;
  float d2 = lengthSquared(toPoint);
  float beyond = max(fma(d2, inversesqrt(d2), -LightEnv.sLightEnvFogStartDistance), 0.0);
  return max(exp2(beyond * -density), LightEnv.sLightEnvFogMinOpacity);
}

// Where the clip position falls in the viewport, from 0 to 1.
vec2 screenOf(vec4 clip) {
  vec3 h = clip.xyw * 0.5;
  vec2 a = h.zz + h.xy;
  vec2 b = vec2(a.x, clip.w - a.y);
  return fma(b, Camera.sViewport.xy, clip.ww * Camera.sViewport.zw) / clip.ww;
}

#ifdef ENV_LIGHTING
float lo16(uint v) { return unpackHalf2x16(v).x; }
float hi16(uint v) { return unpackHalf2x16(v >> 16).x; }

// One clustered environment light at a point: its radius falloff, a spot's
// cone, its colour squared and intensity; particles have no normal.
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
#endif

void shaderMain() {
#ifdef PARTICLE_VERTEX_TEXTURE
  vec3 centre = textureLod(sampler2D(Sampler_sParticlePositionMap, Sampler_sParticlePositionMap_S), IN_COLOR1.xy, 0.0).xyz + IN_POSITION0.xyz;
#else
  vec3 centre = IN_POSITION0.xyz;
#endif
  vec2 uv = sheetUv(floor(IN_COLOR1.z));
  vec2 c = cornerOffset();

#ifdef WORLD_SPACE
  vec3 world = objectPoint(centre);
#ifdef PARTICLE_FACING_3D
  world = world + facing3d(world, c);
#elif defined(ROTATED_3D)
  vec3 offset = rotate(IN_NORMAL1, vec3(c, 0.0));
#ifdef PARTICLE_ROTATION_3D_TEXTURE
  vec4 q = textureLod(sampler2D(Sampler_sParticleRotation3DMap, Sampler_sParticleRotation3DMap_S), IN_COLOR1.xy, 0.0);
  q = inversesqrt(fma(q.w, q.w, fma(q.z, q.z, fma(q.y, q.y, q.x * q.x)))) * q;
  offset = rotate(q, offset);
#endif
  world = world + offset;
#endif
  vec3 view = linear3(world, Camera.sViewMatrix) + Camera.sViewMatrix[3].xyz;
#ifdef PARTICLE_FACING
  // With 3D rotation the 2D-facing offset is the corner's own, unpivoted,
  // and fog and light stay at the centre.
  view.xy = view.xy + facing2d(c);
#endif
#else
  vec3 view = linear3(objectPoint(centre), Camera.sViewMatrix) + Camera.sViewMatrix[3].xyz;
#ifdef PARTICLE_FACING
  c = facing2d(c);
#endif
  view.xy = view.xy + c;
#endif
  // Back to the world from the view, as the shaders do for fog and light
  // (but with 3D rotation).
#ifndef WORLD_SPACE
  vec3 world = linear3(view, Camera.sInvViewMatrix) + Camera.sInvViewMatrix[3].xyz;
#elif !defined(PARTICLE_ROTATION_3D)
  world = linear3(view, Camera.sInvViewMatrix) + Camera.sInvViewMatrix[3].xyz;
#endif

  vec4 clip = clipOf(view);
  float depth = (1.0 / Camera.sCameraFar) * -view.z;
#ifdef ENV_LIGHTING
  vec3 light = lightAt(world, screenOf(clip), depth);
  vec4 colour = vec4(fma(vec3(IN_TEXCOORD2), light - 1.0, vec3(1.0)) * IN_COLOR0.rgb, IN_COLOR0.a);
#else
  vec4 colour = IN_COLOR0;
#endif
  colour = colour + colour;
#ifdef PARTICLE_VERTEX_TEXTURE
  colour = colour * textureLod(sampler2D(Sampler_sParticleColorMap, Sampler_sParticleColorMap_S), IN_COLOR1.xy, 0.0);
#endif
  OUT(V_TEXCOORD0, colour);
  OUT(V_TEXCOORD1, vec4(uv, IN_POSITION0.w, fogAmount(world - Camera.sCameraPosition)));
  // A soft particle's depth; its screen position too, but one with 3D
  // rotation (even facing) finds that from the window position.
#if defined(SOFT_DEPTH_TEST) && defined(PARTICLE_ROTATION_3D)
#ifdef PARTICLE_SMOOTH_ANIMATION
  OUT(V_TEXCOORD2, vec4(sheetUv(IN_COLOR1.w), fract(IN_COLOR1.z), depth));
#else
  OUT(V_TEXCOORD5, vec4(depth, 0.0, 0.0, 0.0));
#endif
#else
#ifdef PARTICLE_SMOOTH_ANIMATION
  OUT(V_TEXCOORD2, vec4(sheetUv(IN_COLOR1.w), fract(IN_COLOR1.z), 0.0));
#endif
#ifdef SOFT_DEPTH_TEST
  OUT(V_TEXCOORD5, vec4(screenOf(clip), depth, 0.0));
#endif
#endif
  OUT(V_POSITION, clip);
}
