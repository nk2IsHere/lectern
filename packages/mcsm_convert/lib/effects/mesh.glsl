// The Mesh effect: the lit surface of every S2 material, written once.
// Flags are the exe's feature defines; the slicer gives each form its material
// buffers (…_B), samplers (…_S) and varyings (IN_…).
// A surface flag (SURFACE_X), varying (IN_X) or interface flag (TWO_SIDED,
// NO_CLAMP, HAS_HBAO, the transparent layer's depth as ALPHA_LAYER) says a
// material of the program may have it, and
// SURF(X) inside its block whether this one does: true in a program of one
// material, so the compiler keeps the arithmetic as written; a read of the
// material's flag bits in a program of many (the one-builder spec, G1).
// UNLIT and ANIMATED are not read at run time: they drop the light and
// change the vertex stage, so their materials have programs of their own;
// nor is HAS_O1, a second target.
#define MATERIAL_BASE(i) uintBitsToFloat(BufferMaterialBase_B.data[i])
#define MATERIAL_MAIN(i) uintBitsToFloat(BufferMaterialMain_B.data[i])

float lo16(uint v) { return unpackHalf2x16(v).x; }
float hi16(uint v) { return unpackHalf2x16(v >> 16).x; }
vec4 row(uint a, uint b) { return vec4(lo16(a), hi16(a), lo16(b), hi16(b)); }

struct SurfaceIn {
  vec2 uv0;
  vec2 uv1;
  vec2 sphere;
  vec4 color;
  vec4 vertexData;
  vec3 position;
  vec3 vertexNormal;
  vec4 tangent;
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

#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)
#define SAMPLE(name, uv) texture(sampler2D(name, name##_S), uv)
#define IN_FRAGCOORD vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w)
#define IN_FRONT vec4(gl_FrontFacing ? 1.0 : 0.0)
// SURFACE
#ifndef SURF
#define SURF(X) true
#endif
#ifdef SURFACE_UNLIT
// A key may name light the shader never reads, and then doesn't declare.
#undef ENL_TEXTURE
#undef LGT_TEXTURE
#undef ENV_LIGHTING
#undef ENV_KEY_LIGHT
#undef CIN_LIGHTING
#undef BufferLightAmbient_B
#endif

#ifdef HAS_HBAO
float ambientOcclusion(vec2 fragCoord) {
  if (!SURF(HAS_HBAO)) return 1.0;
  vec2 at = fragCoord * Camera.sBackbufferParams.xy * Camera.sHBAOBufferParams.xy;
  ivec2 i = ivec2(uvec2(max(at, vec2(0.0))));
  vec2 f = fract(at);
  float c00 = texelFetch(Sampler_HBAO, i, 0).w;
  float c10 = texelFetch(Sampler_HBAO, i + ivec2(1, 0), 0).w;
  float c01 = texelFetch(Sampler_HBAO, i + ivec2(0, 1), 0).w;
  float c11 = texelFetch(Sampler_HBAO, i + ivec2(1, 1), 0).w;
  return min(1.0 - mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y), 1.0);
}
#else
float ambientOcclusion(vec2 fragCoord) { return 1.0; }
#endif

vec3 fog(vec3 colour, vec3 toPixel) {
  vec3 fogColour = LightEnv.sLightEnvFogColor;
  vec4 p = vec4(LightEnv.sLightEnvFogMinOpacity, LightEnv.sLightEnvFogHeightFalloff, LightEnv.sLightEnvFogDensity, LightEnv.sLightEnvEnlightenIntensity);
  float h = clamp(toPixel.y * p.y, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * p.z : p.z;
  float distance = max(length(toPixel) - LightEnv.sLightEnvFogStartDistance, 0.0);
  float amount = max(exp2(-density * distance), p.x);
  return amount * (colour - fogColour) + fogColour;
}

#if defined(ENV_KEY_LIGHT) || defined(ENV_LIGHTING) || defined(CIN_LIGHTING)
// Moment shadow mapping (Hamburger four moments): the visibility at depth z.
float momentShadow(vec4 stored, float z, float toHalf, float bleed) {
  vec4 m = stored + vec4(-0.035956, 0.0, 0.0, 0.0);
  vec4 q = vec4(
    m.x * 0.222774 + m.y * 0.077197 + m.z * 0.792699 + m.w * 0.031942,
    m.x * 0.154968 + m.y * 0.139463 + m.z * 0.796342 + m.w * -0.172282,
    m.x * 0.145199 + m.y * 0.21202 + m.z * 0.725869 + m.w * -0.275801,
    m.x * 0.163127 + m.y * 0.259143 + m.z * 0.653909 + m.w * -0.337613);
  bool valid = q.x >= 0.000001;
  vec4 b = mix(q, vec4(0.5), toHalf);
  float c0 = b.z - b.x * b.y;
  float c1 = b.y - b.x * b.x;
  float c2 = b.w - b.y * b.y;
  float det = c2 * c1 - c0 * c0;
  float inv1 = 1.0 / c1;
  float t = c0 * inv1;
  float dz = z - b.x;
  float e = z * z - (t * dz + b.y);
  float c3 = (c1 / det) * e;
  float c4 = dz * inv1 - t * c3;
  float k = (1.0 - (c3 * b.y + c4 * b.x)) / c3;
  float p = c4 / c3;
  float root = sqrt(p * p * 0.25 - k);
  float z2 = p * -0.5 - root;
  float z3 = p * -0.5 + root;
  vec4 w = z3 < z ? vec4(z2, z, 1.0, 1.0)
         : z2 < z ? vec4(z, z2, 0.0, 1.0) : vec4(0.0);
  float n = b.y + (w.x * z3 - (z3 + w.x) * b.x);
  float s = clamp(w.w * (n / ((z3 - w.y) * (z - z2))) + w.z, 0.0, 1.0);
  return valid ? clamp((1.0 - s - bleed) / (1.0 - bleed), 0.0, 1.0) : 0.0;
}
#endif

#if defined(ENV_KEY_LIGHT) || defined(ENV_LIGHTING)
float envShadow(vec4 stored, float z) {
  return momentShadow(stored, z - Scene.sShadowMomentDepthBias.y, Scene.sShadowMomentDepthBias.x, Scene.sShadowLightBleedReduction);
}
#endif

#ifdef CIN_LIGHTING
#endif

#ifdef ENL_TEXTURE
vec3 enlightenBounce(vec2 uv) {
  vec4 irradiance = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 0.0));
  vec3 rgb = irradiance.rgb * irradiance.a;
#ifdef CIN_LIGHTING
  // The rig desaturates bounced light (the weights are luminance × 8).
  float luminance = dot(rgb, vec3(2.4, 4.72, 0.88));
  return LightCin.sLightCinEnlightenSaturation * (rgb * 8.0 - luminance) + luminance;
#else
  return rgb * 8.0;
#endif
}

vec3 enlighten(vec3 normal, float scale) {
  vec2 uv = IN_TEXCOORD2.zw;
  vec4 direction = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 1.0));
  vec3 d = direction.xyz * 2.0 - 1.0;
  float wrap = (dot(normal, d) * 0.5 + 0.5) / max(direction.w, 0.0001);
  return enlightenBounce(uv) * (scale * wrap);
}
#endif

#ifdef BufferLightAmbient_B

// A colour channel of the ambient light: Geomerics' non-linear L1 fit.
float ambientChannel(vec4 sh, vec3 normal) {
  float r1 = dot(sh.yzw, sh.yzw);
  float rs = inversesqrt(max(r1, 0.0001));
  float ratio = (rs * r1) / max(sh.x, 0.0001);
  float q = dot(normal, rs * sh.yzw) * 0.5 + 0.5;
  float qp = exp2(log2(max(q, 0.0001)) * (ratio * 2.0 + 1.0));
  float a = ratio * 2.0 + 2.0;
  float fit = (1.0 - ratio) / (1.0 + ratio) * (1.0 - a * qp) + qp * a;
  return r1 != 0.0 ? fit * sh.x : sh.x;
}

vec3 ambient(vec3 normal) {
  vec3 a = max(vec3(ambientChannel(LightAmbient.sLightAmbientSHR, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHG, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHB, normal)), vec3(0.0));
#ifdef CIN_LIGHTING
  float luminance = dot(a, vec3(0.3, 0.59, 0.11));
  a = LightCin.sLightCinEnlightenSaturation * (a - luminance) + luminance;
#endif
  return a;
}
#endif

#ifdef LGT_TEXTURE
vec3 lightmap(vec3 normal) {
  vec2 uv = IN_TEXCOORD2.xy;
  vec4 c = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 0.0));
  vec3 base = c.rgb * (c.a * 6.0);
  base *= base;
  vec4 sh = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 1.0)) * 2.0 - 1.0;
  return base * max(dot(vec4(normal * 2.094395, 1.7724539), sh), 0.0);
}
#endif

// Key shadows fade on the surface as modelled, not as normal-mapped.
vec3 shadowNormal;

#ifdef SURFACE_SPECULAR
// Baked light's specular: GGX, with an exponential fresnel and no base reflectance.
struct Specular {
  float a2;
  float ndv;
  vec3 toEye;
  vec3 normal;
};

float ggx(Specular b, vec3 L) {
  vec3 h = normalize(b.toEye + L);
  float ndh = clamp(dot(b.normal, h), 0.0, 1.0);
  float ldh = clamp(dot(L, h), 0.0, 1.0);
  float d = ndh * ndh * (b.a2 - 1.0) + 1.0;
  float fresnel = exp2(ldh * (ldh * -5.55473 - 6.98316)) * 0.96;
#ifdef SURFACE_DIELECTRIC
  if (SURF(DIELECTRIC)) fresnel += 0.04;
#endif
  return b.a2 / (d * d * 3.14159) * fresnel / (b.ndv * (1.0 - b.a2) + b.a2);
}

// What every direct light adds to: its lobe around the reflection.
Specular lit;
vec3 reflection;
float lobePower;
vec3 directSpecular = vec3(0.0);
float lightVisible = 0.0;

float lobe(vec3 L) {
#ifdef SURFACE_DIELECTRIC
  // Water takes the full lobe from direct light too.
  if (SURF(DIELECTRIC)) {
    float ndl = clamp(dot(L, lit.normal), 0.0, 1.0);
    float full = ggx(lit, L) * ndl / (ndl * (1.0 - lit.a2) + lit.a2);
    return ndl > 0.0 ? full : 0.0;
  }
#endif
  return exp2(lobePower * clamp(dot(L, reflection), 0.0, 1.0) - lobePower);
}
#endif

#ifdef ENV_KEY_LIGHT
// The key light's cascades: the first that holds the pixel decides.
float cascadeShadow(vec3 position, vec3 dx, vec3 dy) {
  if (LightEnv.sLightEnvKeyShadowArrayIndices == 0u) return 1.0;
  vec4 p = vec4(position, 1.0), px = vec4(dx, 1.0), py = vec4(dy, 1.0);
  for (int c = 0; c < 4; c++) {
    vec4 ru = texelFetch(sBufferShadowCascades, c * 13 + 4);
    vec4 rv = texelFetch(sBufferShadowCascades, c * 13 + 5);
    vec4 rz = texelFetch(sBufferShadowCascades, c * 13 + 6);
    vec3 at = vec3(dot(p, ru), dot(p, rv), dot(p, rz));
    if (min(min(at.z, at.y), at.x) >= 0.0 && 1.0 >= max(max(at.z, at.y), at.x)) {
      vec4 place = LightEnv.sLightEnvKeyShadowViewports[c];
      vec2 gx = (vec2(dot(px, ru), dot(px, rv)) - at.xy) * place.xy;
      vec2 gy = (vec2(dot(py, ru), dot(py, rv)) - at.xy) * place.xy;
      uint layer = (LightEnv.sLightEnvKeyShadowArrayIndices >> uint(c * 6)) & 63u;
      vec4 stored = textureGrad(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S),
                                vec3(at.xy * place.xy + place.zw, float(layer)), gx, gy);
      return envShadow(stored, at.z);
    }
  }
  return 1.0;
}

vec3 keyLight(vec3 position, vec3 normal, float ao, vec3 dx, vec3 dy,
              inout float keyShadow) {
  float shadow = cascadeShadow(position, dx, dy);
  float strength = LightEnv.sLightEnvKeyShadowModulatedIntensity;
  float ndl = clamp(dot(LightEnv.sLightEnvKeyDirection, normal), 0.0, 1.0);
  if (strength > 0.0) {
    float facing = clamp(dot(LightEnv.sLightEnvKeyDirection, shadowNormal), 0.0, 1.0);
    keyShadow = min(exp2(log2(facing * (shadow - 1.0) + 1.0) * strength), 1.0);
    shadow = 1.0;
  }
  float visible = LightEnv.sKeyLightHBAOParam * (min(ao, shadow) - shadow) + shadow;
  float wrap = clamp(ndl * LightEnv.sLightEnvKeyWrap.x + LightEnv.sLightEnvKeyWrap.y, 0.0, 1.0);
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    directSpecular += LightEnv.sLightEnvKeyColor * (visible * lobe(LightEnv.sLightEnvKeyDirection) * LightEnv.sLightEnvKeySpecularIntensity);
    lightVisible += visible;
  }
#endif
  return wrap * LightEnv.sLightEnvKeyColor * (visible * LightEnv.sLightEnvKeyDiffuseIntensity);
}
#endif

#ifdef CIN_LIGHTING
// The cinematic rig's one shadow map, faded with distance.
float cinShadow(vec3 position) {
  if (LightCin.sLightCinShadowInvDeltaDistance == 0.0) return 1.0;
  vec4 p = vec4(position, 1.0);
  vec2 uv = vec2(dot(p, LightCin.sLightCinWorldToShadow[0]), dot(p, LightCin.sLightCinWorldToShadow[1]));
  vec4 stored = texture(sampler2D(Sampler_sEVSMShadow1, Sampler_sEVSMShadow1_S), uv);
  float s = momentShadow(stored, dot(p, LightCin.sLightCinWorldToShadow[2]) - Scene.sShadowCinMomentDepthBias.y, Scene.sShadowCinMomentDepthBias.x, Scene.sShadowCinLightBleedReduction);
  float fade = clamp(IN_TEXCOORD4.w * Camera.sCameraFar * LightCin.sLightCinShadowInvDeltaDistance + LightCin.sLightCinShadowMinDistance, 0.0, 1.0);
  return fade * (1.0 - s) + s;
}

// A rig light's three rows: colour and diffuse intensity; wrap, specular and
// shadow intensity; direction and ambient occlusion.
vec3 cinLight(vec4 colour, vec4 shape, vec4 direction, vec3 normal, float ao, float shadow) {
  float a = shape.w * (shadow - 1.0) + 1.0;
  float visible = direction.w * (min(ao, a) - a) + a;
  float n = clamp(dot(direction.xyz, normal), 0.0, 1.0);
  float wrap = clamp(n * shape.x + shape.y, 0.0, 1.0);
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    directSpecular += colour.xyz * (visible * lobe(direction.xyz) * shape.z);
    lightVisible += visible;
  }
#endif
  return wrap * colour.xyz * (visible * colour.w);
}
#endif

#ifdef ENV_LIGHTING

struct Projection {
  vec4 u, v, depth, w;
  vec4 atlas;
};

// A light's shadow projection: a spot's matrix, or the face of the point
// light's tetrahedron that L falls in.
Projection projection(uint i, uvec4 info, vec3 L, bool spot) {
  const float S = 0.000015259022, H = 0.000007629511;
  float xlo = float(info.x & 0xffffu), xhi = float(info.x >> 16);
  float ylo = float(info.y & 0xffffu), yhi = float(info.y >> 16);
  uvec4 a = LightEnvDataHigh.sLightEnvShadowMatrixData[int(i * 2u)], b = LightEnvDataHigh.sLightEnvShadowMatrixData[int(i * 2u + 1u)];
  Projection p;
  if (spot) {
    p.u = row(a.x, a.y);
    p.v = row(a.z, a.w);
    p.depth = row(b.x, b.y);
    p.w = row(b.z, b.w);
    p.atlas = vec4(xlo, xhi, ylo, yhi) * S;
    return p;
  }
  float f0 = -L.z * 0.816497 + -L.y * -0.57735;
  float f1 = -L.z * -0.816497 + -L.y * -0.57735;
  float f2 = -L.y * 0.57735 + -L.x * -0.816497;
  float f3 = -L.y * 0.57735 + -L.x * 0.816497;
  float m = max(f0, max(f1, max(f2, f3)));
  if (f0 == m) {
    p.atlas = vec4(xlo * S, xhi * H, ylo * S, xhi * H + yhi * S);
    p.depth = row(a.x, a.y);
    p.u = Scene.sTetrahedralMatrices[0];
    p.v = Scene.sTetrahedralMatrices[1];
    p.w = Scene.sTetrahedralMatrices[2];
  } else if (f1 == m) {
    p.atlas = vec4(xlo * S, xhi * H, ylo * S, yhi * S);
    p.depth = row(a.z, a.w);
    p.u = Scene.sTetrahedralMatrices[3];
    p.v = Scene.sTetrahedralMatrices[4];
    p.w = Scene.sTetrahedralMatrices[5];
  } else if (f2 == m) {
    p.atlas = vec4(xlo * H, xhi * S, ylo * S + xlo * H, yhi * S);
    p.depth = row(b.x, b.y);
    p.u = Scene.sTetrahedralMatrices[6];
    p.v = Scene.sTetrahedralMatrices[7];
    p.w = Scene.sTetrahedralMatrices[8];
  } else {
    p.atlas = vec4(xlo * H, xhi * S, ylo * S, yhi * S);
    p.depth = row(b.z, b.w);
    p.u = Scene.sTetrahedralMatrices[9];
    p.v = Scene.sTetrahedralMatrices[10];
    p.w = Scene.sTetrahedralMatrices[11];
  }
  return p;
}

// One environment light; keyShadow keeps the darkest key shadow.
vec3 environmentLight(uint i, vec3 position, vec3 normal, float ao,
                      vec3 dx, vec3 dy, inout float keyShadow) {
  uvec4 head = LightEnvDataHigh.sLightEnvPositionData[int(i)];
  vec3 lightPos = uintBitsToFloat(LightEnvDataHigh.sLightEnvPositionData[int(i)]).xyz;
  vec3 toLight = lightPos - position;
  float d2 = dot(toLight, toLight);
  float invRadius = lo16(head.w);
  if (d2 * (abs(invRadius) * abs(invRadius)) >= 1.0) return vec3(0.0);
  bool spot = invRadius < 0.0;
  float rd = inversesqrt(d2);
  float distance = d2 * rd;
  vec3 L = rd * toLight;
  float cone = 1.0;
  if (spot) {
    uint w = LightEnvDataHigh.sLightEnvDirectionData[int(i)].w;
    vec3 axis = uintBitsToFloat(LightEnvDataHigh.sLightEnvDirectionData[int(i)]).xyz;
    float c = clamp(hi16(w) * (dot(-L, axis) - lo16(w)), 0.0, 1.0);
    cone = c * c;
  }
  if (!(cone > 0.0)) return vec3(0.0);
  float falloff = exp2(log2(1.0 - min(abs(invRadius) * distance, 1.0)) * hi16(head.w));
  float attenuation = falloff * cone;

  uvec4 info = LightEnvDataHigh.sLightEnvShadowViewportData[int(i)];
  vec3 gobo = vec3(1.0);
  float shadow = 1.0;
  if (int(info.z) != 65535) {
    Projection p = projection(i, info, L, spot);
    vec4 from = vec4(-toLight, 1.0);
    float iw = 1.0 / max(dot(from, p.w), 0.0001);
    vec2 uv = vec2(dot(from, p.u), dot(from, p.v)) * iw;
    float z = dot(from, p.depth) * iw;
    vec4 fx = vec4(dx - lightPos, 1.0), fy = vec4(dy - lightPos, 1.0);
    vec2 gx = vec2(dot(fx, p.u), dot(fx, p.v)) / max(dot(fx, p.w), 0.0001) - uv;
    vec2 gy = vec2(dot(fy, p.u), dot(fy, p.v)) / max(dot(fy, p.w), 0.0001) - uv;
    uint goboLayer = (info.z >> 8) & 0xffu;
    if (goboLayer != 255u) {
      gobo = textureGrad(sampler2DArray(Sampler_sLightEnvShadowGoboMap, Sampler_sLightEnvShadowGoboMap_S),
                         vec3(uv, float(goboLayer)), gx, gy).rgb;
    }
    vec2 atlasUV = clamp(uv, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
    uint layer = info.z & 0xffu;
    if (layer != 255u) {
      vec4 stored = textureGrad(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S),
                                vec3(atlasUV, float(layer)),
                                gx * p.atlas.xy, gy * p.atlas.xy);
      shadow = envShadow(stored, z);
    }
    float keyStrength = hi16(info.w);
    if (keyStrength > 0.0) {
      float ndl = clamp(attenuation * dot(L, shadowNormal), 0.0, 1.0);
      float k = exp2(log2(ndl * (shadow - 1.0) + 1.0) * keyStrength);
      keyShadow = min(k, keyShadow);
      shadow = 1.0;
    }
  }

  float aoFlag = (info.w & 0x100u) != 0u ? 1.0 : 0.0;
  float visible = aoFlag * (min(ao, shadow) - shadow) + shadow;
  if (!(visible > 0.0)) return vec3(0.0);

  uvec4 c = LightEnvDataHigh.sLightEnvColorData[int(i)];
  vec3 colour = vec3(float(c.x & 0xffu), float((c.x >> 8) & 0xffu),
                     float((c.x >> 16) & 0xffu)) * 0.003921569;
  float ndl = clamp(dot(L, normal), 0.0, 1.0);
  float wrap = clamp(ndl * lo16(c.w) + hi16(c.w), 0.0, 1.0);
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    directSpecular += (colour * colour * gobo) * (visible * attenuation * lobe(L) * hi16(c.z));
    lightVisible += visible * attenuation;
  }
#endif
  return (colour * colour * gobo) * wrap * (lo16(c.z) * (visible * attenuation));
}
#endif

#ifdef SURFACE_SPECULAR
// How much of the environment a gloss reflects at this angle.
float environmentSpecular(float gloss, float ndv) {
  vec3 c = gloss * vec3(1.0416666, 0.475, 0.018229166) + vec3(0.0, 0.0, -0.015625);
  float e = c.x * min(exp2(ndv * -9.28), c.y) + c.z;
#ifdef SURFACE_DIELECTRIC
  if (SURF(DIELECTRIC)) e += (gloss * 0.25 + 0.75 - e) * 0.04;
#endif
  return max(e, 0.0);
}

#ifdef ENL_TEXTURE
vec3 enlightenSpecular(Specular b) {
  vec2 uv = IN_TEXCOORD2.zw;
  vec3 d = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 1.0)).xyz * 2.0 - 1.0;
  // A direction under the surface is pushed back up to its horizon.
  vec3 l = b.normal * max(-dot(d, b.normal), 0.0) + d;
  float lengthSquared = max(dot(l, l), 0.0001);
  float rs = inversesqrt(lengthSquared);
  vec3 L = l * rs;
  float ndl = clamp(dot(L, b.normal), 0.0, 1.0);
#ifdef SURFACE_SHEEN
  if (SURF(SHEEN)) {
    vec3 h = b.toEye + L;
    h *= inversesqrt(dot(h, h));
    float ldh = clamp(dot(L, h), 0.0, 1.0);
    float fresnel = exp2(ldh * (ldh * -5.55473 - 6.98316));
    vec3 s = (lengthSquared * rs) * enlightenBounce(uv) * (fresnel * ndl * 0.30557773);
    return ndl > 0.0 ? s : vec3(0.0);
  }
#endif
  float visible = ndl / (ndl * (1.0 - b.a2) + b.a2);
  vec3 s = ggx(b, L) * visible * (lengthSquared * rs) * enlightenBounce(uv);
  return ndl > 0.0 ? s : vec3(0.0);
}
#endif

#ifdef LGT_TEXTURE
vec3 lightmapSpecular(Specular b, float environment) {
  vec2 uv = IN_TEXCOORD2.xy;
  vec4 c = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 0.0));
  vec3 base = c.rgb * (c.a * 6.0);
  base *= base;
  vec4 sh = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 1.0)) * 2.0 - 1.0;
  float lengthSquared = dot(sh.xyz, sh.xyz);
  float rs = inversesqrt(max(lengthSquared, 0.0001));
  float len = rs * lengthSquared;
  float diffuseRest = max((sh.w * 2.0 - len * 1.5256567) * 0.886227, 0.0);
  return ggx(b, sh.xyz * rs) * (len * 1.829114) * base + environment * diffuseRest * base;
}
#endif
#endif

void shaderMain() {
  vec3 position = IN_TEXCOORD6.xyz;
  SurfaceIn s;
#ifdef IN_TEXCOORD0
  s.uv0 = IN_TEXCOORD0.xy;
  s.uv1 = IN_TEXCOORD0.zw;
#endif
  s.position = position;
#ifdef IN_COLOR0
  s.color = IN_COLOR0;
#endif
#ifdef IN_TEXCOORD1
  s.vertexData = IN_TEXCOORD1;
#endif
#ifdef IN_TEXCOORD5
  s.vertexNormal = IN_TEXCOORD5.xyz;
#endif
#ifdef IN_TEXCOORD3
  s.tangent = IN_TEXCOORD3;
#endif
  vec3 normal = vec3(0.0);
#ifdef IN_TEXCOORD5
  if (SURF(IN_TEXCOORD5)) {
    // The shipped shaders normalise only for a surface that reflects, and
    // then every light term shares it; the rest read the interpolated normal
    // as is.
    normal = IN_TEXCOORD5.xyz;
#ifdef SURFACE_REFLECTS
    if (SURF(REFLECTS)) normal = normalize(normal);
#endif
#ifdef TWO_SIDED
    if (SURF(TWO_SIDED)) normal = gl_FrontFacing ? normal : -normal;
#endif
  }
#endif
  shadowNormal = normal;
#ifdef SURFACE_NORMAL
  if (SURF(NORMAL)) {
    vec3 geometric = normalize(IN_TEXCOORD5.xyz);
    shadowNormal = geometric;
    vec3 tangent = normalize(IN_TEXCOORD3.xyz);
    vec3 bitangent = cross(geometric, tangent) * IN_TEXCOORD3.w;
    vec3 mapped = normalize(surfaceNormal(s));
    normal = mapped.x * tangent + mapped.y * bitangent + mapped.z * geometric;
  }
#endif
  vec3 toEye = normalize(Camera.sCameraPosition - position);
  s.normal = normal;
#ifdef SURFACE_REFLECTS
  if (SURF(REFLECTS)) s.sphere = reflect(-toEye, normal).xy * 0.5 + 0.5;
#endif
  SurfaceOut m;
  m.alpha = 1.0;
  m.glow = 0.0;
  m.emissive = vec3(0.0);
  m.specular = vec3(0.0);
  m.gloss = 0.0;
  m.glowAlpha = 0.0;
  surface(s, m);
#ifndef SURFACE_UNLIT
  float ao = ambientOcclusion(gl_FragCoord.xy);
  vec3 dx = dFdxCoarse(position) + position;
  vec3 dy = dFdyCoarse(position) + position;

#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    float rough = max(1.0 - m.gloss, 0.02);
    lit.a2 = rough * rough;
    lit.ndv = clamp(dot(toEye, normal), 0.0, 1.0);
    lit.toEye = toEye;
    lit.normal = normal;
    reflection = reflect(-toEye, normal);
#ifdef SURFACE_SHEEN
    if (SURF(SHEEN)) {
#ifdef LOBE_POWER
      lobePower = LOBE_POWER;
#endif
    } else
#endif
    {
      float g2 = m.gloss * m.gloss;
      lobePower = exp2(g2 * g2 * 10.0 + 1.528766);
    }
  }
#endif
  vec3 direct = vec3(0.0);
  float keyShadow = 1.0;
#ifdef ENV_KEY_LIGHT
  direct = keyLight(position, normal, ao, dx, dy, keyShadow);
#endif
#ifdef ENV_LIGHTING
  vec2 depth = texelFetch(sLightEnvDepthParameters, 0).xy;
  float slice = min(max(log2(IN_TEXCOORD4.w) * depth.x + depth.y, 0.0), 16.0);
  ivec3 cell = ivec3(ivec2(gl_FragCoord.xy) >> 5, int(slice));
  uvec4 mask = texelFetch(Sampler_sLightGrid, cell, 0) & LightEnv.sLightEnvValidLightMask;
  for (int word = 0; word < 4; word++) {
    uint bits = mask[word];
    while (bits != 0u) {
      int bit = findLSB(bits);
      bits &= ~(1u << uint(bit));
      direct += environmentLight(uint(bit + word * 32), position, normal, ao,
                                 dx, dy, keyShadow);
    }
  }
#endif
  vec3 light = direct * keyShadow;
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    directSpecular *= keyShadow;
    lightVisible *= keyShadow;
  }
#endif
  float bakedScale = LightEnv.sLightEnvEnlightenIntensity;
  vec3 specular = vec3(0.0);
#ifdef CIN_LIGHTING
  float cin = cinShadow(position);
  light *= LightCin.sLightCinLightEnvIntensity;
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    directSpecular *= LightCin.sLightCinLightEnvIntensity;
    lightVisible *= LightCin.sLightCinLightEnvIntensity;
  }
#endif
  light += cinLight(vec4(LightCin.sLightCinColor0, LightCin.sLightCinDiffuseIntensity0),
                    vec4(LightCin.sLightCinWrap0, LightCin.sLightCinSpecularIntensity0, LightCin.sLightCinShadowIntensity0),
                    vec4(LightCin.sLightCinDirection0, LightCin.sLightCinAmbientOcclusion0), normal, ao, cin)
         + cinLight(vec4(LightCin.sLightCinColor1, LightCin.sLightCinDiffuseIntensity1),
                    vec4(LightCin.sLightCinWrap1, LightCin.sLightCinSpecularIntensity1, LightCin.sLightCinShadowIntensity1),
                    vec4(LightCin.sLightCinDirection1, LightCin.sLightCinAmbientOcclusion1), normal, ao, cin)
         + cinLight(vec4(LightCin.sLightCinColor2, LightCin.sLightCinDiffuseIntensity2),
                    vec4(LightCin.sLightCinWrap2, LightCin.sLightCinSpecularIntensity2, LightCin.sLightCinShadowIntensity2),
                    vec4(LightCin.sLightCinDirection2, LightCin.sLightCinAmbientOcclusion2), normal, ao, cin);
  bakedScale *= LightCin.sLightCinEnlightenIntensity;
#endif
#ifdef ENL_TEXTURE
  light += enlighten(normal, ao * bakedScale);
#endif
#ifdef BufferLightAmbient_B
  light += ambient(normal) * (ao * bakedScale);
#endif
#ifdef LGT_TEXTURE
  light += lightmap(normal) * (ao * keyShadow);
#endif
#ifdef IN_COLOR0
  if (SURF(IN_COLOR0)) light += IN_COLOR0.xyz * ao;
#endif
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) {
    Specular b = lit;
    float environment = environmentSpecular(m.gloss, b.ndv);
    specular = directSpecular;
#ifdef ENL_TEXTURE
    specular += enlightenSpecular(b) * (ao * bakedScale);
#endif
#ifdef LGT_TEXTURE
    specular += lightmapSpecular(b, environment) * (ao * keyShadow);
#endif
#ifdef BufferLightAmbient_B
    specular += ambient(reflect(-toEye, normal)) * environment * (ao * bakedScale);
#endif
#ifdef IN_COLOR1
    if (SURF(IN_COLOR1)) specular += environment * ao * IN_COLOR1.xyz;
#endif
#ifdef MESH_SPECULAR_ENVIRONMENT
    // The cube map, kept down to a floor where no light reaches.
    vec4 cube = textureLod(samplerCube(Sampler_sEnvironmentMap, Sampler_sEnvironmentMap_S), reflection,
                           (1.0 - m.gloss) * Object.sObjectReflectionMipCount);
    vec3 sky = cube.rgb * Object.sObjectReflectionColor * cube.w;
    sky *= sky;
    float floorShare = Object.sReflectionIntensityShadow;
    specular += environment * ao * (clamp(lightVisible, 0.0, 1.0) * (sky - sky * floorShare) + sky * floorShare);
#endif
  }
#endif
#endif

#ifdef SURFACE_UNLIT
  vec3 colour = m.emissive;
#else
  vec3 tint = Object.sObjectDiffuseColor;
#ifdef SURFACE_UNTINTED
  if (SURF(UNTINTED)) tint = vec3(1.0);
#endif
  vec3 colour = light * (m.albedo * tint) + m.emissive;
#ifdef SURFACE_SPECULAR
  if (SURF(SPECULAR)) colour += specular * m.specular;
#endif
#endif
  colour = fog(colour, position - Camera.sCameraPosition);

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * Scene.sColorPlaneColor.xyz, Scene.sColorPlaneColor.w);
  colour *= Camera.sExposure;

#ifdef Sampler_sAlphaMeshLinearDepth_S
  // Behind the transparent layer in front, this one fades by that layer's cover.
  if (SURF(ALPHA_LAYER)) {
    vec4 layer = texture(sampler2D(Sampler_sAlphaMeshLinearDepth, Sampler_sAlphaMeshLinearDepth_S),
                         gl_FragCoord.xy * Camera.sBackbufferParams.xy);
    if (IN_TEXCOORD4.w >= layer.x + layer.y * 0.003921569 - 0.000001 && 0.0 >= layer.z) {
      m.alpha *= 1.0 - layer.w;
      m.glowAlpha *= 1.0 - layer.w;
    }
  }
#endif
#ifdef NO_CLAMP
  if (!SURF(NO_CLAMP)) colour = min(colour, vec3(4.0));
#else
  colour = min(colour, vec3(4.0));
#endif
  o0 = floatBitsToUint(vec4(colour, m.alpha));
#ifdef HAS_O1
  o1 = floatBitsToUint(vec4(Camera.sExposedColorToBuffer * m.glow, 0.0, 0.0, m.glowAlpha));
#endif
}
