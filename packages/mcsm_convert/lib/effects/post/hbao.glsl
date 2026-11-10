// Horizon-based ambient occlusion: a number of directions (by quality) of a
// number of steps, each tap scored by how far it rises over the surface. On a
// deinterleaved layer the jitter is the layer's and depth its own target; on
// the whole picture the jitter comes from the noise table and depth from the
// linear depth. The normal is the G-buffer's, or rebuilt from depth.
// Features: HBAO_RECONSTRUCT_NORMALS HBAO_DEINTERLEAVED
#ifdef HBAO_DEINTERLEAVED
#define DEPTH(uv) SAMPLE_LOD(Sampler_sPostInput0, uv)
#define STEP_TEXEL HBAO.sLayerRes_TexelSize.xy
#else
#define DEPTH(uv) SAMPLE(Sampler_sLinearDepthMap, uv)
#define STEP_TEXEL HBAO.sFullRes_TexelSize.xy
#endif

// The directions' rotations, as the shipped shaders' constants have them.
#if HBAO_DIRECTIONS == 3
const vec2 TURN[3] = vec2[3](vec2(1.0, 0.0), vec2(-0.49999902, 0.866026), vec2(-0.50000197, -0.86602426));
#elif HBAO_DIRECTIONS == 4
const vec2 TURN[4] = vec2[4](vec2(1.0, 0.0), vec2(7.9075363e-7, 1.0), vec2(-1.0, 0.0000015815073),
                             vec2(-0.000002372261, -1.0));
#elif HBAO_DIRECTIONS == 6
const vec2 TURN[6] = vec2[6](
  vec2(1.0, 0.0), vec2(0.5000005, 0.86602515), vec2(-0.49999902, 0.866026),
  vec2(-1.0, 0.0000015815073), vec2(-0.50000197, -0.86602426), vec2(0.49999744, -0.8660269));
#else
const vec2 TURN[8] = vec2[8](
  vec2(1.0, 0.0), vec2(0.70710707, 0.70710653), vec2(7.9075363e-7, 1.0), vec2(-0.70710593, 0.7071076),
  vec2(-1.0, 0.0000015815073), vec2(-0.7071082, -0.7071054), vec2(-0.000002372261, -1.0),
  vec2(0.707105, -0.70710856));
#endif

vec3 viewPosition(vec2 uv, float depth) {
  return vec3(fma(uv, HBAO.sUVToView.xy, HBAO.sUVToView.zw) * depth, depth);
}

float depthAt(vec2 uv) { return DEPTH(uv * HBAO.sTargetScale.xy).x * HBAO.sHBAODepthRange; }

float lengthSquared(vec3 v) { return fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)); }

#if defined(HBAO_RECONSTRUCT_NORMALS) && !defined(HBAO_DEINTERLEAVED)
// The cross of the shorter horizontal and shorter vertical step to a
// neighbour (the deinterleaved form reads them rebuilt by its split).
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

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float raw = DEPTH(uv * HBAO.sTargetScale.xy).x;
  float depth = raw * HBAO.sHBAODepthRange;
  vec3 centre = viewPosition(uv, depth);
  vec3 normal = surfaceNormal(uv, centre);
#ifdef HBAO_DEINTERLEAVED
  vec3 jitter = HBAO.sJitter.xyz;
#else
  vec3 jitter = textureLod(sampler2D(Sampler_sNoiseLUT, Sampler_sNoiseLUT_S), gl_FragCoord.xy / HBAO.sNoiseTexSize, 0.0).xyz;
#endif
  float radius = min(HBAO.sRadius / depth, HBAO.sMaxRadiusPixels);
  float stride = radius * (1.0 / float(HBAO_STEPS + 1));
  float first = fma(jitter.z, stride, 1.0);

  float occlusion = 0.0;
  for (int d = 0; d < HBAO_DIRECTIONS; d++) {
    vec2 turn = TURN[d];
    vec2 dir = vec2(fma(jitter.x, turn.x, -(jitter.y * turn.y)), fma(jitter.x, turn.y, jitter.y * turn.x));
    float along = first;
    for (int s = 0; s < HBAO_STEPS; s++) {
      vec2 at = fma(roundEven(along * dir), STEP_TEXEL, uv);
      vec3 v = viewPosition(at, depthAt(at)) - centre;
      float d2 = lengthSquared(v);
      float falloff = clamp(fma(d2, HBAO.sNegInvRadius2, 1.0), 0.0, 1.0);
      occlusion = fma(clamp(fma(dot(normal, v), inversesqrt(d2), -HBAO.sAngleBias), 0.0, 1.0), falloff, occlusion);
      along = fma(radius, 1.0 / float(HBAO_STEPS + 1), along);
    }
  }

  float visible = clamp(fma(-(occlusion * (HBAO.sIntensity * HBAO.sAOmultiplier)), 1.0 / float(HBAO_DIRECTIONS * HBAO_STEPS), 1.0), 0.0, 1.0);
  float fadeStart = HBAO.sMaxDistance - HBAO.sDistanceFalloff;
  float fade = clamp(fma(raw, HBAO.sHBAODepthRange, -fadeStart) / (HBAO.sMaxDistance - fadeStart), 0.0, 1.0);
  float packed = clamp(1.0 / HBAO.sProjectionParams.z * depth, 0.0, 1.0);
  vec2 parts = fract(packed * vec2(1.0, 255.0));
  vec4 result = vec4(fma(-parts.y, 0.003921569, parts.x), parts.y, 1.0, fma(fade, 1.0 - visible, visible));
  OUT(o0, HBAO.sMaxDistance < depth ? vec4(1.0) : result);
}
