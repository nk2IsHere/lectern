// The standard surface over the standard block, as the slicer's
// standard_surface.glsl draws it from the defines of a material's fields: a
// field that the material lacks has its bit clear. The normal, specular and
// emissive maps and the environment are the specialized features
// NORMAL_MAP, SPECULAR_MAP, EMISSIVE_MAP and ENVIRONMENT, set where the
// material has them. The textures are the material's by role,
// Sampler_sMaterialInput0 to 4 for the base, the normal map, the specular
// map, the emissive map and the sphere map, the middle three declared with
// MAPS. A field reads the coordinate slot that the block gives it. PULLED
// samples the texture arrays at the layers of the material table's row
// pulledMaterial.y.
// A program whose surfaces are all opaque sets SURFACE_OPAQUE.
#ifndef SURFACE_OPAQUE
#define SURFACE_OPAQUE false
#endif
struct SurfaceIn {
  vec2 uv0;
  vec2 uv1;
  vec2 sphere;
  vec3 normal;
};

struct SurfaceOut {
  vec3 albedo;
  vec3 emissive;
  float alpha;
  float glow;
  vec3 specular;
  float gloss;
  float glowAlpha;
};

const int STANDARD_ROLE_ENVIRONMENT = 4;

// The texel of the texture of role [role] at [uv].
vec4 standardTexture(int role, vec2 uv) {
#if PULLED
  float layer = float(pulledMaterials.data[pulledMaterial.y + uint(role >> 2)][role & 3]);
#define STANDARD_SAMPLE(n) texture(sampler2DArray(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S), vec3(uv, layer))
#else
#define STANDARD_SAMPLE(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S), uv)
#endif
  switch (role) {
    case 0: return STANDARD_SAMPLE(0);
#if MAPS
    case 1: return STANDARD_SAMPLE(1);
    case 2: return STANDARD_SAMPLE(2);
    case 3: return STANDARD_SAMPLE(3);
#endif
    default: return STANDARD_SAMPLE(4);
  }
}

// The coordinates of texture field [field] from its slot.
vec2 standardCoordinates(SurfaceIn s, int field) {
  return (Standard.bits.z & (1u << uint(field))) != 0u ? s.uv1 : s.uv0;
}

// Whether the surface reflects: it reads the sphere map or normalises its
// normal.
bool surfaceReflects() {
  return FEATURE(ENVIRONMENT) || standardHas(STANDARD_NORMALIZED);
}

vec3 surfaceNormal(SurfaceIn s) {
  vec4 n = standardTexture(STANDARD_FIELD_NORMAL, standardCoordinates(s, STANDARD_FIELD_NORMAL));
  float scale = Standard.scalars.y;
  float y = n.y * 2.0 + -(1.0);
  float z = (n.z * 2.0 + -(1.0)) * scale;
  float w = (n.w * 2.0 + -(1.0)) * scale;
  return inversesqrt(y * y + (z * z + w * w)) * vec3(w, z, y);
}

vec3 standardEnvironment(SurfaceIn s) {
  float intensity = Standard.emissive.w;
  if (standardHas(STANDARD_ENVIRONMENT_MASK)) {
    vec2 at = standardHas(STANDARD_ENVIRONMENT_SPHERE_MASK) ? s.sphere : standardCoordinates(s, STANDARD_FIELD_MASK);
    intensity = standardTexture(STANDARD_ROLE_ENVIRONMENT, at).w * intensity;
  }
  return intensity * standardTexture(STANDARD_ROLE_ENVIRONMENT, s.sphere).xyz;
}

void surface(SurfaceIn s, inout SurfaceOut o) {
  vec4 base = vec4(1.0);
  if (standardHas(STANDARD_BASE)) {
    base = standardTexture(STANDARD_FIELD_BASE, standardCoordinates(s, STANDARD_FIELD_BASE));
  }
  // The test of the base's alpha times the opacity is one fused step, as
  // the compiled slice programs take it.
  float alpha = Standard.baseColor.w;
  float test = alpha + -(Standard.scalars.x);
  if (standardHas(STANDARD_ALPHA_BASE)) {
    test = fma(base.w, alpha, -(Standard.scalars.x));
    alpha = base.w * alpha;
  }
  if (standardHas(STANDARD_ALPHA_TEST) && 0.0 >= test) discard;

  vec3 colour = standardHas(STANDARD_BASE) ? base.xyz * Standard.baseColor.xyz : Standard.baseColor.xyz;
  vec3 emissive = Standard.emissive.xyz;
  if (FEATURE(EMISSIVE_MAP)) {
    emissive = standardTexture(STANDARD_FIELD_EMISSIVE, standardCoordinates(s, STANDARD_FIELD_EMISSIVE)).xyz * emissive;
  }
  // Most materials have an environment without any strength.
  if (FEATURE(ENVIRONMENT) && Standard.emissive.w != 0.0) {
    if (standardHas(STANDARD_ENVIRONMENT_EMISSIVE)) {
      emissive = standardEnvironment(s) + emissive;
    } else {
      colour = standardEnvironment(s) + colour;
    }
  }

  if (SHADING == 0.0) {
    o.emissive = colour;
  } else {
    o.albedo = colour;
    o.emissive = emissive;
  }

  bool direct = FEATURE(ENV_LIGHTING) || FEATURE(ENV_KEY_LIGHT) || FEATURE(CIN_LIGHTING);
  if (SHADING != 3.0 || direct) {
    o.specular = Standard.specular.xyz;
    if (FEATURE(SPECULAR_MAP)) {
      vec4 map = standardTexture(STANDARD_FIELD_SPECULAR, standardCoordinates(s, STANDARD_FIELD_SPECULAR));
      vec3 specularMap = standardHas(STANDARD_SPECULAR_RED) ? vec3(map.x) : map.xyz;
      o.specular = specularMap * o.specular;
    }
  }
  if (standardHas(STANDARD_GLOSS)) {
    float gloss = Standard.specular.w;
    if (FEATURE(SPECULAR_MAP) && standardHas(STANDARD_GLOSS_RED)) {
      gloss = standardTexture(STANDARD_FIELD_SPECULAR, standardCoordinates(s, STANDARD_FIELD_SPECULAR)).x;
    }
    o.gloss = clamp(gloss, 0.0, 1.0);
  }

  if (!SURFACE_OPAQUE && standardHas(STANDARD_ALPHA_BLEND)) o.alpha = clamp(alpha, 0.0, 1.0) * Object.sObjectAlpha;
  if (standardHas(STANDARD_GLOW_EMISSIVE)) {
    o.glow = o.emissive.z * 0.11 + (o.emissive.y * 0.59 + o.emissive.x * 0.3);
    if (standardHas(STANDARD_GLOW)) o.glow = o.glow * Standard.scalars.z;
  } else if (standardHas(STANDARD_GLOW)) {
    o.glow = Standard.scalars.z;
  }
  if (standardHas(STANDARD_GLOW_ALPHA)) o.glowAlpha = o.alpha;
}
