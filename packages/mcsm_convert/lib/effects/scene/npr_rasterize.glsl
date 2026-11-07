// The compute-generated ink lines: black, fogged and desaturated like the
// scene, drawn only on what they lie in front of, and inside the stencil mask
// where the object has one.
void shaderMain() {
  vec2 uv = IN_FRAGCOORD.xy * Camera.sBackbufferParams.xy;
#ifdef VAR_LINE_STENCIL_MASK_TEST
  ivec2 pixel = ivec2(1.0 / Camera.sBackbufferParams.xy * uv);
  uint stencil = texelFetch(Sampler_sStencil, pixel, 0).y;
  if (int(stencil & uint(Object.sStencilMask)) != Object.sStencilRef) discard;
#endif
  if (!(SAMPLE(Sampler_sLinearDepthMap, uv).x >= IN_TEXCOORD4.w - 0.000001)) discard;

  vec3 toPixel = IN_TEXCOORD6.xyz - Camera.sCameraPosition;
  float h = clamp(toPixel.y * LightEnv.sLightEnvFogHeightFalloff, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * LightEnv.sLightEnvFogDensity : LightEnv.sLightEnvFogDensity;
  float distance = max(length(toPixel) - LightEnv.sLightEnvFogStartDistance, 0.0);
  float amount = max(exp2(-density * distance), LightEnv.sLightEnvFogMinOpacity);
  vec3 colour = LightEnv.sLightEnvFogColor - amount * LightEnv.sLightEnvFogColor;

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  OUT(o0, vec4(Scene.sColorPlaneColor.w * (luminance * Scene.sColorPlaneColor.xyz - colour) + colour, 0.0));
}
