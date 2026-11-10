// The old screen-space light passes, one per define. The directional
// shadow (LIGHT_DIRECTIONAL): four PCF taps of the shadow map, scattered by
// a random rotation of the kernel, each weighted by the G-buffer normal's
// light term; depth packed beside it. A projected texture's shadow or colour
// (LIGHT_PROJECTED_SHADOW, LIGHT_PROJECTED_COLOR): the pixel projected into
// the light, read where it falls inside, else nothing or the gutter colour.
vec3 lightSpace(vec2 uv, vec3 row, vec3 offset) {
  return fma(vec3(SAMPLE(Sampler_sLinearDepthMap, uv).x), row, offset);
}

#if defined(LIGHT_DIRECTIONAL)
float tap(vec2 offset, vec3 at) {
  return textureLod(sampler2DShadow(Sampler_sShadowMap, Sampler_sShadowMap_S), vec3(offset + at.xy, at.z), 0.0);
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 g = SAMPLE(Sampler_sGBuffer0Map, uv).xyz;
  vec2 n = fma(g.xy, vec2(4.0), vec2(-2.0));
  float s = fma(n.y, n.y, n.x * n.x);
  vec2 k = fma(vec2(-s), vec2(0.25, 0.5), vec2(1.0));
  vec3 normal = vec3(sqrt(max(k.x, 0.0)) * n, k.y);
  float facing = fma(normal.z, Shadow.sShadowDirection.z, fma(normal.y, Shadow.sShadowDirection.y, normal.x * Shadow.sShadowDirection.x));
  float lit = clamp(g.z + facing, 0.0, 1.0) * Shadow.sShadowLightIntensity * 0.25;
  vec4 r = fma(SAMPLE(Sampler_sRandomLookup, uv * 20.0), vec4(2.0), vec4(-1.0));
  vec4 k0 = Shadow.sShadowPCFKernel[0], k1 = Shadow.sShadowPCFKernel[1];
  float d = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  vec3 at = fma(vec3(d), IN_TEXCOORD1.xyz, Shadow.sShadowMatrix0[3].xyz);
  at.z = min(at.z, 0.999);
  float t0 = tap(fma(k0.xx, r.xy, r.zw * k0.yy), at), t1 = tap(fma(k0.zz, r.xy, r.zw * k0.ww), at);
  float t2 = tap(fma(k1.xx, r.xy, r.zw * k1.yy), at), t3 = tap(fma(k1.zz, r.xy, r.zw * k1.ww), at);
  vec2 packed = fract(d * vec2(1.0, 255.0));
  OUT(o0, vec4(fma(-packed.y, 0.003921569, packed.x), packed.y, normal.x,
               fma(t3, lit, fma(t2, lit, fma(t1, lit, t0 * lit)))));
}
#else
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 p = fma(vec3(SAMPLE(Sampler_sLinearDepthMap, uv).x), IN_TEXCOORD1.xyw, Shadow.sShadowMatrix0[3].xyw);
  bool inside = all(greaterThanEqual(vec2(-p.z), p.xy)) && all(greaterThanEqual(p.xy, vec2(p.z)));
  if (inside) {
    vec4 m = p.xxyy * Shadow.sShadowTextureMatrix0;
    vec2 at = fma(Shadow.sShadowTextureMatrix1, vec2(p.z), m.zw + m.xy) / vec2(p.z);
#ifdef LIGHT_PROJECTED_COLOR
    OUT(o0, SAMPLE(Sampler_sProjectedMap, at) * Shadow.sShadowLightColor);
#else
    OUT(o0, vec4(SAMPLE(Sampler_sGBuffer0Map, uv).xy, vec2(SAMPLE(Sampler_sProjectedMap, at).x * Shadow.sShadowLightIntensity)));
#endif
  } else {
#ifdef LIGHT_PROJECTED_COLOR
    OUT(o0, Shadow.sShadowGutterColor);
#else
    OUT(o0, vec4(0.0));
#endif
  }
}
#endif
