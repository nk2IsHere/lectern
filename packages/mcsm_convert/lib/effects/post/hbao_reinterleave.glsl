// The sixteen quarter-size results back into one picture.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 p = floor(uv * HBAO(3).zw) * 0.25;
  vec2 cellPart = mix(-fract(abs(p)), fract(abs(p)), greaterThanEqual(p, -p));
  vec2 at = cellPart * HBAO(4).zw * 4.0 + floor(uv * HBAO(4).zw) + 0.5;
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, at * HBAO(3).xy));
}
