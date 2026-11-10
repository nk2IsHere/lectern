// Particles' pixels: the sprite's texel, or two frames of its sheet blended
// (smooth animation), times the particle's colour; a soft particle fades
// where it nears the opaque depth; then fog, the scene's desaturation and
// exposure.
// Features: ENV_LIGHTING ALPHA_TEST VAR_OUTPUT_DEPTH SOFT_DEPTH_TEST PARTICLE_FACING PARTICLE_FACING_3D PARTICLE_SMOOTH_ANIMATION PARTICLE_VERTEX_TEXTURE PARTICLE_ROTATION_3D PARTICLE_ROTATION_3D_TEXTURE PARTICLE_TEXCOORD
#ifdef SOFT_DEPTH_TEST
// How far the opaque depth lies behind the particle, in units of half the
// far plane, as a fade over that range.
float softFade() {
#ifdef PARTICLE_ROTATION_3D
  // A particle with 3D rotation (even facing) finds its pixel from the window position.
  vec2 uv = gl_FragCoord.xy * Camera.sBackbufferParams.xy;
#ifdef PARTICLE_SMOOTH_ANIMATION
  float depth = IN_TEXCOORD2.w;
#else
  float depth = IN_TEXCOORD5.x;
#endif
#else
  vec2 uv = IN_TEXCOORD5.xy;
  float depth = IN_TEXCOORD5.z;
#endif
  float behind = SAMPLE(Sampler_sLinearDepthMap, uv).x - depth;
  return clamp(behind * (Camera.sCameraFar + Camera.sCameraFar), 0.0, 1.0);
}
#endif

void shaderMain() {
  float desaturation = (1.0 - IN_TEXCOORD1.z) * Scene.sColorPlaneColor.w;
#ifdef PARTICLE_SMOOTH_ANIMATION
  vec4 first = SAMPLE(Sampler_sDiffuseMap, IN_TEXCOORD1.xy);
  vec4 texel = fma(IN_TEXCOORD2.zzzz, SAMPLE(Sampler_sDiffuseMap, IN_TEXCOORD2.xy) - first, first);
#else
  vec4 texel = SAMPLE(Sampler_sDiffuseMap, IN_TEXCOORD1.xy);
#endif
  vec3 fog = LightEnv.sLightEnvFogColor;
  vec3 c = fma(texel.rgb, IN_TEXCOORD0.rgb, -fog);
  float alpha = texel.a * IN_TEXCOORD0.a;
#ifdef SOFT_DEPTH_TEST
  alpha = softFade() * alpha;
#endif
#ifdef ALPHA_TEST
  if (Instance.sAlphaRef >= alpha) discard;
#endif
  c = fma(IN_TEXCOORD1.www, c, fog);
  float luminance = fma(c.b, 0.11, fma(c.g, 0.59, c.r * 0.3));
  c = fma(vec3(desaturation), fma(vec3(luminance), Scene.sColorPlaneColor.rgb, -c), c);
  OUT(o0, vec4(c * Camera.sExposure, alpha));
}
