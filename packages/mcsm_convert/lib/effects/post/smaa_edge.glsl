// SMAA's colour edge detection, with local contrast adaptation.
float delta(vec3 c, vec2 uv) {
  vec3 d = abs(c - SAMPLE(Sampler_sPostInput0, uv).rgb);
  return max(d.z, max(d.y, d.x));
}

void shaderMain() {
  vec3 c = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).rgb;
  vec2 d = vec2(delta(c, IN_TEXCOORD1.xy), delta(c, IN_TEXCOORD1.zw));
  vec2 edges = vec2(greaterThanEqual(d, vec2(0.1)));
  if (edges.x + edges.y == 0.0) discard;
  float peak = max(max(delta(c, IN_TEXCOORD2.xy), max(d.y, d.x)), 0.0);
  peak = max(delta(c, IN_TEXCOORD2.zw), peak);
  peak = max(max(peak, delta(c, IN_TEXCOORD3.xy)), delta(c, IN_TEXCOORD3.zw));
  OUT(o0, vec4(vec2(greaterThanEqual(d, vec2(peak * 0.5))) * edges, 0.0, 0.0));
}
