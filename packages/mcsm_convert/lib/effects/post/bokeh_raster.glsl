// Bokeh sprites drawn: the pattern's texel (one per channel, offset for
// chromatic aberration) times the sprite's colour; with the depth test a
// sprite in the far blur is cut where the scene lies in front of it.
// Features: BOKEH_GS BOKEH_ABERRATION BOKEH_ZTEST BOKEH_SCALE_OCCLUSION
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.yz;
#ifdef BOKEH_ZTEST
  vec2 at = gl_FragCoord.xy / vec2(Post.sBokehDomainSizeX, Post.sBokehDomainSizeY);
  if (-Post.sBokehBlurThreshold < fma(SAMPLE_LOD(Sampler_NewDepthOfField, at).w, 2.0, -1.0)) {
    if (SAMPLE_LOD(Sampler_sLinearDepthMap, at).x < IN_TEXCOORD0.w) discard;
  }
#endif
#ifdef BOKEH_ABERRATION
  vec3 u = clamp(uv.xxx + Post.sBokehAberrationOffsetsX, 0.0, 1.0);
  vec3 v = clamp(uv.yyy + Post.sBokehAberrationOffsetsY, 0.0, 1.0);
  vec3 pattern = vec3(SAMPLE(Sampler_sBokehPattern, vec2(u.x, v.x)).x, SAMPLE(Sampler_sBokehPattern, vec2(u.y, v.y)).x,
                      SAMPLE(Sampler_sBokehPattern, vec2(u.z, v.z)).x);
#else
  vec3 pattern = vec3(SAMPLE(Sampler_sBokehPattern, uv).x);
#endif
  OUT(o0, vec4(pattern * IN_COLOR0.rgb, 1.0));
}
