// Horizon-based ambient occlusion on one deinterleaved layer: six directions of
// four steps, each tap scored by how far it rises over the surface.
vec3 viewPosition(vec2 uv, float depth) {
  return vec3((uv * HBAO(0).xy + HBAO(0).zw) * depth, depth);
}

float depthAt(vec2 uv) {
  return SAMPLE_LOD(Sampler_sPostInput0, uv * HBAO(2).xy).x * HBAO(11).w;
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
  float raw = SAMPLE_LOD(Sampler_sPostInput0, uv * HBAO(2).xy).x;
  float depth = raw * HBAO(11).w;
  vec3 centre = viewPosition(uv, depth);
  vec3 normal = storedNormal(uv);
  float stride = min(HBAO(12).x / depth, HBAO(12).y) * 0.2;
  float first = HBAO(5).z * stride + 1.0;

  float occlusion = 0.0;
  for (int d = 0; d < 6; d++) {
    vec2 turn = TURN[d];
    vec2 dir = vec2(HBAO(5).x * turn.x - HBAO(5).y * turn.y, HBAO(5).x * turn.y + HBAO(5).y * turn.x);
    for (int s = 0; s < 4; s++) {
      vec2 at = roundEven((first + stride * float(s)) * dir) * HBAO(4).xy + uv;
      vec3 v = viewPosition(at, depthAt(at)) - centre;
      float d2 = dot(v, v);
      float falloff = clamp(d2 * HBAO(12).z + 1.0, 0.0, 1.0);
      occlusion += clamp(dot(normal, v) * inversesqrt(d2) - HBAO(12).w, 0.0, 1.0) * falloff;
    }
  }

  float visible = clamp(1.0 - occlusion * (HBAO(13).y * HBAO(13).x) * 0.041666668, 0.0, 1.0);
  float fadeStart = HBAO(14).w - HBAO(11).z;
  float fade = clamp((raw * HBAO(11).w - fadeStart) / (HBAO(14).w - fadeStart), 0.0, 1.0);
  float packed = clamp(1.0 / HBAO(8).z * depth, 0.0, 1.0);
  float low = fract(packed * 255.0);
  vec4 result = vec4(fract(packed) - low * 0.003921569, low, 1.0, fade * (1.0 - visible) + visible);
  OUT(o0, HBAO(14).w < depth ? vec4(1.0) : result);
}
