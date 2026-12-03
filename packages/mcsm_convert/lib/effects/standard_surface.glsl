// The standard surface. It draws a material from the fields of its glTF
// material and MCSM_material, in place of a generated surface() in the Mesh
// effect. A program binds each field the material has with a define
// STANDARD_<FIELD> before this file and leaves the others undefined. A texture
// field is a read macro, as STANDARD_BASE(uv), with its coordinates in
// STANDARD_BASE_UV. The one shader set design lists the fields and switches
// in "The standard surface".
//
// The lighting model is one of STANDARD_UNLIT, STANDARD_DIFFUSE,
// STANDARD_SPECULAR_LOBES, STANDARD_CLOTH and STANDARD_WATER.

#if defined(STANDARD_SPECULAR_LOBES) || defined(STANDARD_CLOTH) || defined(STANDARD_WATER)
#define SURFACE_SPECULAR
#endif
#ifdef STANDARD_CLOTH
#define SURFACE_SHEEN
#endif
#ifdef STANDARD_WATER
#define SURFACE_DIELECTRIC
#endif
#ifdef STANDARD_UNLIT
#define SURFACE_UNLIT
#endif
#ifdef STANDARD_UNTINTED
#define SURFACE_UNTINTED
#endif
#if defined(STANDARD_ENVIRONMENT) || defined(STANDARD_NORMALIZED)
#define SURFACE_REFLECTS
#endif

#ifdef STANDARD_NORMAL
#define SURFACE_NORMAL
vec3 surfaceNormal(SurfaceIn s) {
  vec4 n = STANDARD_NORMAL(STANDARD_NORMAL_UV);
  float y = n.y * 2.0 + -(1.0);
#ifdef STANDARD_NORMAL_SCALE
  float z = (n.z * 2.0 + -(1.0)) * STANDARD_NORMAL_SCALE;
  float w = (n.w * 2.0 + -(1.0)) * STANDARD_NORMAL_SCALE;
#else
  float z = n.z * 2.0 + -(1.0);
  float w = n.w * 2.0 + -(1.0);
#endif
  return inversesqrt(y * y + (z * z + w * w)) * vec3(w, z, y);
}
#endif

#ifdef STANDARD_ENVIRONMENT
vec3 standardEnvironment(SurfaceIn s) {
  float intensity = STANDARD_ENVIRONMENT_FACTOR;
#ifdef STANDARD_ENVIRONMENT_MASK
  intensity = STANDARD_ENVIRONMENT_MASK * intensity;
#endif
  return intensity * STANDARD_ENVIRONMENT(s.sphere).xyz;
}
#endif

void surface(SurfaceIn s, inout SurfaceOut o) {
#ifdef STANDARD_BASE
  vec4 base = STANDARD_BASE(STANDARD_BASE_UV);
#else
  vec4 base = vec4(1.0);
#endif
#ifdef STANDARD_ALPHA_BASE
  float alpha = base.w;
#ifdef STANDARD_OPACITY
  alpha = alpha * STANDARD_OPACITY;
#endif
#elif defined(STANDARD_OPACITY)
  float alpha = STANDARD_OPACITY;
#else
  float alpha = 1.0;
#endif
#ifdef STANDARD_ALPHA_TEST
  if (0.0 >= alpha + -(STANDARD_ALPHA_REF)) discard;
#endif

#ifdef STANDARD_BASE_FACTOR
#ifdef STANDARD_BASE
  vec3 colour = base.xyz * STANDARD_BASE_FACTOR;
#else
  vec3 colour = STANDARD_BASE_FACTOR;
#endif
#elif defined(STANDARD_BASE)
  vec3 colour = base.xyz;
#else
  vec3 colour = vec3(0.0);
#endif

  vec3 emissive = vec3(0.0);
#ifdef STANDARD_EMISSIVE_FACTOR
#ifdef STANDARD_EMISSIVE
  emissive = STANDARD_EMISSIVE(STANDARD_EMISSIVE_UV).xyz * STANDARD_EMISSIVE_FACTOR;
#else
  emissive = STANDARD_EMISSIVE_FACTOR;
#endif
#endif
#ifdef STANDARD_ENVIRONMENT
#ifdef STANDARD_ENVIRONMENT_EMISSIVE
  emissive = standardEnvironment(s) + emissive;
#else
  colour = standardEnvironment(s) + colour;
#endif
#endif

#ifdef STANDARD_UNLIT
  o.emissive = colour;
#else
  o.albedo = colour;
  o.emissive = emissive;
#endif

#if !defined(STANDARD_CLOTH) || defined(LOBE_POWER)
#ifdef STANDARD_SPECULAR_RED
  vec3 specularMap = vec3(STANDARD_SPECULAR(STANDARD_SPECULAR_UV).x);
#elif defined(STANDARD_SPECULAR)
  vec3 specularMap = STANDARD_SPECULAR(STANDARD_SPECULAR_UV).xyz;
#endif
#if defined(STANDARD_SPECULAR) && defined(STANDARD_SPECULAR_FACTOR)
  o.specular = specularMap * STANDARD_SPECULAR_FACTOR;
#elif defined(STANDARD_SPECULAR)
  o.specular = specularMap;
#elif defined(STANDARD_SPECULAR_FACTOR)
  o.specular = STANDARD_SPECULAR_FACTOR;
#elif defined(SURFACE_SPECULAR)
  o.specular = vec3(1.0);
#endif
#endif
#ifdef STANDARD_GLOSS
  o.gloss = clamp(STANDARD_GLOSS, 0.0, 1.0);
#endif

#ifdef STANDARD_ALPHA_BLEND
  o.alpha = clamp(alpha, 0.0, 1.0) * Object.sObjectAlpha;
#endif
#ifdef STANDARD_GLOW_EMISSIVE
  o.glow = o.emissive.z * 0.11 + (o.emissive.y * 0.59 + o.emissive.x * 0.3);
#ifdef STANDARD_GLOW
  o.glow = o.glow * STANDARD_GLOW;
#endif
#elif defined(STANDARD_GLOW)
  o.glow = STANDARD_GLOW;
#endif
#ifdef STANDARD_GLOW_ALPHA
  o.glowAlpha = o.alpha;
#endif
}
