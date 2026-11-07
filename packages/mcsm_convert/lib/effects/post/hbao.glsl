// Horizon-based ambient occlusion on one deinterleaved layer: six directions of
// four steps, each tap scored by how far it rises over the surface.
vec3 viewPosition(vec2 uv, float depth) {
  return vec3((uv * HBAO.sUVToView.xy + HBAO.sUVToView.zw) * depth, depth);
}

float depthAt(vec2 uv) {
  return SAMPLE_LOD(Sampler_sPostInput0, uv * HBAO.sTargetScale.xy).x * HBAO.sHBAODepthRange;
}

vec3 storedNormal(vec2 uv) {
  vec2 n = SAMPLE(Sampler_sPostInput1, uv).xy * 4.0 - 2.0;
  float s = dot(n, n);
  return vec3(sqrt(max(1.0 - s * 0.25, 0.0)) * n, -(1.0 - s * 0.5));
}

// The directions' rotations, as the shipped shader's constants have them.
const vec2 TURN[6] = vec2[6](
  vec2(1.0, 0.0), vec2(0.5000005, 0.86602515), vec2(-0.49999902, 0.866026),
  vec2(-1.0, 0.0000015815073), vec2(-0.50000197, -0.86602426), vec2(0.49999744, -0.8660269));

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float raw = SAMPLE_LOD(Sampler_sPostInput0, uv * HBAO.sTargetScale.xy).x;
  float depth = raw * HBAO.sHBAODepthRange;
  vec3 centre = viewPosition(uv, depth);
  vec3 normal = storedNormal(uv);
  float stride = min(HBAO.sRadius / depth, HBAO.sMaxRadiusPixels) * 0.2;
  float first = HBAO.sJitter.z * stride + 1.0;

  float occlusion = 0.0;
  for (int d = 0; d < 6; d++) {
    vec2 turn = TURN[d];
    vec2 dir = vec2(HBAO.sJitter.x * turn.x - HBAO.sJitter.y * turn.y, HBAO.sJitter.x * turn.y + HBAO.sJitter.y * turn.x);
    for (int s = 0; s < 4; s++) {
      vec2 at = roundEven((first + stride * float(s)) * dir) * HBAO.sLayerRes_TexelSize.xy + uv;
      vec3 v = viewPosition(at, depthAt(at)) - centre;
      float d2 = dot(v, v);
      float falloff = clamp(d2 * HBAO.sNegInvRadius2 + 1.0, 0.0, 1.0);
      occlusion += clamp(dot(normal, v) * inversesqrt(d2) - HBAO.sAngleBias, 0.0, 1.0) * falloff;
    }
  }

  float visible = clamp(1.0 - occlusion * (HBAO.sIntensity * HBAO.sAOmultiplier) * 0.041666668, 0.0, 1.0);
  float fadeStart = HBAO.sMaxDistance - HBAO.sDistanceFalloff;
  float fade = clamp((raw * HBAO.sHBAODepthRange - fadeStart) / (HBAO.sMaxDistance - fadeStart), 0.0, 1.0);
  float packed = clamp(1.0 / HBAO.sProjectionParams.z * depth, 0.0, 1.0);
  float low = fract(packed * 255.0);
  vec4 result = vec4(fract(packed) - low * 0.003921569, low, 1.0, fade * (1.0 - visible) + visible);
  OUT(o0, HBAO.sMaxDistance < depth ? vec4(1.0) : result);
}
