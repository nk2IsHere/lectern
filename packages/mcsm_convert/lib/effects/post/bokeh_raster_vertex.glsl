// A bokeh sprite's vertex: its size from the far blur at its point (scaled
// by how much of its 3 × 3 neighbourhood is blurred as far, when occlusion
// scales it), its brightness spread over its area, and a quad corner (or
// the point, which the geometry form expands).
// Features: BOKEH_GS BOKEH_ABERRATION BOKEH_ZTEST BOKEH_SCALE_OCCLUSION
const vec4 CORNER[4] = vec4[4](vec4(0.0, 0.0, -1.0, 1.0), vec4(1.0, 0.0, 1.0, 1.0), vec4(0.0, 1.0, -1.0, -1.0),
                               vec4(1.0, 1.0, 1.0, -1.0));
const vec2 TAP[9] = vec2[9](vec2(-1.5, -1.5), vec2(0.5, -1.5), vec2(1.5, -1.5), vec2(-1.5, 0.5), vec2(0.5, 0.5),
                            vec2(1.5, 0.5), vec2(-1.5, 1.5), vec2(0.5, 1.5), vec2(1.5, 1.5));

void shaderMain() {
  vec2 p = IN_POSITION0.xy;
  vec4 centre = SAMPLE_LOD(Sampler_NewDepthOfField, p);
  float coc = fma(centre.w, 2.0, -1.0);
  vec2 size = vec2(textureSize(Sampler_NewDepthOfField, 0));
  float sprite = fma(min(Post.sDepthOfFieldFarMax, 0.5) * 2.0 * abs(coc), Post.sBokehMaxSize - Post.sBokehMinSize, Post.sBokehMinSize);
  float scale = 1.0;
#ifdef BOKEH_SCALE_OCCLUSION
  // How many of the nine taps are not blurred less than this point.
  float count = 0.0;
  for (int i = 0; i < 9; i++) {
    float theirs = fma(SAMPLE_LOD(Sampler_NewDepthOfField, TAP[i] / size + p).w, 2.0, -1.0);
    count = count + (theirs < -Post.sBokehBlurThreshold ? 0.0 : (coc < theirs ? -1.0 : -0.0)) + 1.0;
  }
  scale = count * 0.11111111;
  sprite = scale * sprite;
#endif
  float area = max(sprite * Post.sBokehDomainSizeX * 0.225 * (sprite * Post.sBokehDomainSizeX * 0.225) * 3.14159, 0.000001);
  float brightness = exp2(log2(min(1.0 / area, 1.0)) * Post.sBokehFalloff);
#ifdef BOKEH_GS
  vec2 uv = vec2(0.0);
  vec2 offset = vec2(0.0);
#else
  vec4 corner = CORNER[int(uint(max(IN_TEXCOORD0.x, 0.0)))];
  vec2 uv = corner.xy;
  vec2 offset = sprite * corner.zw;
#endif
#ifdef BOKEH_ZTEST
  float depth = SAMPLE_LOD(Sampler_sLinearDepthMap, p).x;
#else
  float depth = 0.0;
#endif
  OUT(V_TEXCOORD0, vec4(sprite, uv, depth));
  OUT(V_COLOR0, vec4(scale * brightness * centre.rgb, size.x / max(size.y, 0.000001)));
  vec2 at = fma(p, vec2(2.0, -2.0), vec2(-1.0, 1.0));
#ifndef BOKEH_GS
  at = fma(offset, vec2(1.0, size.x / size.y), at);
#endif
  OUT(V_POSITION, vec4(at, 0.0, 1.0));
}
