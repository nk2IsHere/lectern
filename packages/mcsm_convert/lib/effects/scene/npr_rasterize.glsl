// The compute-generated ink lines: black, fogged and desaturated like the
// scene, drawn only on what they lie in front of, and inside the stencil mask
// where the object has one.
void shaderMain() {
  vec2 uv = IN_FRAGCOORD.xy * CAMERA(10).xy;
#ifdef VAR_LINE_STENCIL_MASK_TEST
  ivec2 pixel = ivec2(1.0 / CAMERA(10).xy * uv);
  uint stencil = texelFetch(Sampler_sStencil, pixel, 0).y;
  if (int(stencil & BufferObject_B.data[14].y) != int(BufferObject_B.data[14].x)) discard;
#endif
  if (!(SAMPLE(Sampler_sLinearDepthMap, uv).x >= IN_TEXCOORD4.w - 0.000001)) discard;

  vec3 toPixel = IN_TEXCOORD6.xyz - CAMERA(8).xyz;
  float h = clamp(toPixel.y * LIGHT_ENV(6).y, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * LIGHT_ENV(6).z : LIGHT_ENV(6).z;
  float distance = max(length(toPixel) - LIGHT_ENV(5).w, 0.0);
  float amount = max(exp2(-density * distance), LIGHT_ENV(6).x);
  vec3 colour = LIGHT_ENV(5).xyz - amount * LIGHT_ENV(5).xyz;

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  OUT(o0, vec4(SCENE(0).w * (luminance * SCENE(0).xyz - colour) + colour, 0.0));
}
