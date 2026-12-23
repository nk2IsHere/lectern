// The light of Mesh of Minecraft2.exe, mesh_clustered's, as the slicer's
// Mesh effect has it: the ambient occlusion, fog, moment shadows,
// Enlighten, the ambient light, the lightmap, the specular lobes, the key
// light's cascades, the cinematic rig and the clustered environment
// lights. The light model's statics and constants and SHADING choose the
// terms. AMBIENT adds the ambient light to a form with Enlighten.
#ifndef AMBIENT
#define AMBIENT 0
#endif
float lo16(uint v) { return unpackHalf2x16(v).x; }
float hi16(uint v) { return unpackHalf2x16(v >> 16).x; }
vec4 row(uint a, uint b) { return vec4(lo16(a), hi16(a), lo16(b), hi16(b)); }

float ambientOcclusion(vec2 fragCoord) {
  if (!standardDraws(STANDARD_HBAO)) return 1.0;
  vec2 at = fragCoord * Camera.sBackbufferParams.xy * Camera.sHBAOBufferParams.xy;
  ivec2 i = ivec2(uvec2(max(at, vec2(0.0))));
  vec2 f = fract(at);
  float c00 = texelFetch(Sampler_HBAO, i, 0).w;
  float c10 = texelFetch(Sampler_HBAO, i + ivec2(1, 0), 0).w;
  float c01 = texelFetch(Sampler_HBAO, i + ivec2(0, 1), 0).w;
  float c11 = texelFetch(Sampler_HBAO, i + ivec2(1, 1), 0).w;
  return min(1.0 - mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y), 1.0);
}

vec3 fog(vec3 colour, vec3 toPixel) {
  vec3 fogColour = LightEnv.sLightEnvFogColor;
  vec4 p = vec4(LightEnv.sLightEnvFogMinOpacity, LightEnv.sLightEnvFogHeightFalloff, LightEnv.sLightEnvFogDensity, LightEnv.sLightEnvEnlightenIntensity);
  float h = clamp(toPixel.y * p.y, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * p.z : p.z;
  float distance = max(length(toPixel) - LightEnv.sLightEnvFogStartDistance, 0.0);
  float amount = max(exp2(-density * distance), p.x);
  return amount * (colour - fogColour) + fogColour;
}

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

float envShadow(vec4 stored, float z) {
  return momentShadow(stored, z - Scene.sShadowMomentDepthBias.y, Scene.sShadowMomentDepthBias.x, Scene.sShadowLightBleedReduction);
}

#if ENLIGHTEN
vec3 enlightenBounce(vec2 uv) {
  vec4 irradiance = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 0.0));
  vec3 rgb = irradiance.rgb * irradiance.a;
#if CIN_LIGHTING
  // The rig desaturates bounced light (the weights are luminance × 8).
  float luminance = dot(rgb, vec3(2.4, 4.72, 0.88));
  return LightCin.sLightCinEnlightenSaturation * (rgb * 8.0 - luminance) + luminance;
#else
  return rgb * 8.0;
#endif
}
#endif

#if ENLIGHTEN
vec3 enlighten(vec3 normal, float scale) {
  vec2 uv = lightUv.zw;
  vec4 direction = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 1.0));
  vec3 d = direction.xyz * 2.0 - 1.0;
  float wrap = (dot(normal, d) * 0.5 + 0.5) / max(direction.w, 0.0001);
  return enlightenBounce(uv) * (scale * wrap);
}
#endif

// A colour channel of the ambient light: Geomerics' non-linear L1 fit.
#if !ENLIGHTEN || AMBIENT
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
#endif

#if !ENLIGHTEN || AMBIENT
vec3 ambient(vec3 normal) {
  vec3 a = max(vec3(ambientChannel(LightAmbient.sLightAmbientSHR, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHG, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHB, normal)), vec3(0.0));
#if CIN_LIGHTING
  float luminance = dot(a, vec3(0.3, 0.59, 0.11));
  a = LightCin.sLightCinEnlightenSaturation * (a - luminance) + luminance;
#endif
  return a;
}
#endif

#if LIGHTMAP
vec3 lightmap(vec3 normal) {
  vec2 uv = lightUv.xy;
  vec4 c = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 0.0));
  vec3 base = c.rgb * (c.a * 6.0);
  base *= base;
  vec4 sh = texture(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 1.0)) * 2.0 - 1.0;
  return base * max(dot(vec4(normal * 2.094395, 1.7724539), sh), 0.0);
}
#endif

// Key shadows fade on the surface as modelled, not as normal-mapped.
vec3 shadowNormal;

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
  if (SHADING == 4.0) fresnel += 0.04;
  return b.a2 / (d * d * 3.14159) * fresnel / (b.ndv * (1.0 - b.a2) + b.a2);
}

// What every direct light adds to: its lobe around the reflection.
Specular lit;
vec3 reflection;
float lobePower;
vec3 directSpecular = vec3(0.0);
float lightVisible = 0.0;

float lobe(vec3 L) {
  // Water takes the full lobe from direct light too.
  if (SHADING == 4.0) {
    float ndl = clamp(dot(L, lit.normal), 0.0, 1.0);
    float full = ggx(lit, L) * ndl / (ndl * (1.0 - lit.a2) + lit.a2);
    return ndl > 0.0 ? full : 0.0;
  }
  return exp2(lobePower * clamp(dot(L, reflection), 0.0, 1.0) - lobePower);
}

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
  if (SHADING >= 2.0) {
    directSpecular += LightEnv.sLightEnvKeyColor * (visible * lobe(LightEnv.sLightEnvKeyDirection) * LightEnv.sLightEnvKeySpecularIntensity);
    lightVisible += visible;
  }
  return wrap * LightEnv.sLightEnvKeyColor * (visible * LightEnv.sLightEnvKeyDiffuseIntensity);
}

// The cinematic rig's one shadow map, faded with distance.
#if CIN_LIGHTING
float cinShadow(vec3 position) {
  if (LightCin.sLightCinShadowInvDeltaDistance == 0.0) return 1.0;
  vec4 p = vec4(position, 1.0);
  vec2 uv = vec2(dot(p, LightCin.sLightCinWorldToShadow[0]), dot(p, LightCin.sLightCinWorldToShadow[1]));
  vec4 stored = texture(sampler2D(Sampler_sEVSMShadow1, Sampler_sEVSMShadow1_S), uv);
  float s = momentShadow(stored, dot(p, LightCin.sLightCinWorldToShadow[2]) - Scene.sShadowCinMomentDepthBias.y, Scene.sShadowCinMomentDepthBias.x, Scene.sShadowCinLightBleedReduction);
  float fade = clamp(depth.w * Camera.sCameraFar * LightCin.sLightCinShadowInvDeltaDistance + LightCin.sLightCinShadowMinDistance, 0.0, 1.0);
  return fade * (1.0 - s) + s;
}
#endif

// A rig light's three rows: colour and diffuse intensity; wrap, specular and
// shadow intensity; direction and ambient occlusion.
vec3 cinLight(vec4 colour, vec4 shape, vec4 direction, vec3 normal, float ao, float shadow) {
  float a = shape.w * (shadow - 1.0) + 1.0;
  float visible = direction.w * (min(ao, a) - a) + a;
  float n = clamp(dot(direction.xyz, normal), 0.0, 1.0);
  float wrap = clamp(n * shape.x + shape.y, 0.0, 1.0);
  if (SHADING >= 2.0) {
    directSpecular += colour.xyz * (visible * lobe(direction.xyz) * shape.z);
    lightVisible += visible;
  }
  return wrap * colour.xyz * (visible * colour.w);
}

struct Projection {
  vec4 u, v, depth, w;
  vec4 atlas;
};

// A light's shadow projection: a spot's matrix, or the face of the point
// light's tetrahedron that L falls in.
#if ENV_LIGHTING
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
#endif

// One environment light; keyShadow keeps the darkest key shadow.
#if ENV_LIGHTING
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
  if (SHADING >= 2.0) {
    directSpecular += (colour * colour * gobo) * (visible * attenuation * lobe(L) * hi16(c.z));
    lightVisible += visible * attenuation;
  }
  return (colour * colour * gobo) * wrap * (lo16(c.z) * (visible * attenuation));
}
#endif

// How much of the environment a gloss reflects at this angle.
float environmentSpecular(float gloss, float ndv) {
  vec3 c = gloss * vec3(1.0416666, 0.475, 0.018229166) + vec3(0.0, 0.0, -0.015625);
  float e = c.x * min(exp2(ndv * -9.28), c.y) + c.z;
  if (SHADING == 4.0) e += (gloss * 0.25 + 0.75 - e) * 0.04;
  return max(e, 0.0);
}

#if ENLIGHTEN
vec3 enlightenSpecular(Specular b) {
  vec2 uv = lightUv.zw;
  vec3 d = texture(sampler2DArray(Sampler_sEnlightenMap, Sampler_sEnlightenMap_S), vec3(uv, 1.0)).xyz * 2.0 - 1.0;
  // A direction under the surface is pushed back up to its horizon.
  vec3 l = b.normal * max(-dot(d, b.normal), 0.0) + d;
  float lengthSquared = max(dot(l, l), 0.0001);
  float rs = inversesqrt(lengthSquared);
  vec3 L = l * rs;
  float ndl = clamp(dot(L, b.normal), 0.0, 1.0);
  if (SHADING == 3.0) {
    vec3 h = b.toEye + L;
    h *= inversesqrt(dot(h, h));
    float ldh = clamp(dot(L, h), 0.0, 1.0);
    float fresnel = exp2(ldh * (ldh * -5.55473 - 6.98316));
    vec3 s = (lengthSquared * rs) * enlightenBounce(uv) * (fresnel * ndl * 0.30557773);
    return ndl > 0.0 ? s : vec3(0.0);
  }
  float visible = ndl / (ndl * (1.0 - b.a2) + b.a2);
  vec3 s = ggx(b, L) * visible * (lengthSquared * rs) * enlightenBounce(uv);
  return ndl > 0.0 ? s : vec3(0.0);
}
#endif

#if LIGHTMAP
vec3 lightmapSpecular(Specular b, float environment) {
  vec2 uv = lightUv.xy;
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


// The light of the pixel at [position] with [normal], the diffuse light into
// [light] and the specular into [specular], for a lit surface [m]. The
// ambient light is per pixel without Enlighten and per vertex with it. A
// cloth reads its lobe power where the program has direct light.
void lightPixel(SurfaceOut m, vec3 position, vec3 normal, vec3 toEye, out vec3 light, out vec3 specular) {
  bool specularLobes = SHADING >= 2.0;
  bool direct = FEATURE(ENV_LIGHTING) || FEATURE(ENV_KEY_LIGHT) || FEATURE(CIN_LIGHTING);
  float ao = ambientOcclusion(gl_FragCoord.xy);
  vec3 dx = dFdxCoarse(position) + position;
  vec3 dy = dFdyCoarse(position) + position;

  if (specularLobes) {
    float rough = max(1.0 - m.gloss, 0.02);
    lit.a2 = rough * rough;
    lit.ndv = clamp(dot(toEye, normal), 0.0, 1.0);
    lit.toEye = toEye;
    lit.normal = normal;
    reflection = reflect(-toEye, normal);
    if (SHADING == 3.0) {
      if (direct) lobePower = Standard.scalars.w;
    } else {
      float g2 = m.gloss * m.gloss;
      lobePower = exp2(g2 * g2 * 10.0 + 1.528766);
    }
  }
  vec3 directLight = vec3(0.0);
  float keyShadow = 1.0;
  if (FEATURE(ENV_KEY_LIGHT)) directLight = keyLight(position, normal, ao, dx, dy, keyShadow);
#if ENV_LIGHTING
  {
    vec2 depthParameters = texelFetch(sLightEnvDepthParameters, 0).xy;
    float slice = min(max(log2(depth.w) * depthParameters.x + depthParameters.y, 0.0), 16.0);
    ivec3 cell = ivec3(ivec2(gl_FragCoord.xy) >> 5, int(slice));
    uvec4 mask = texelFetch(Sampler_sLightGrid, cell, 0) & LightEnv.sLightEnvValidLightMask;
    for (int word = 0; word < 4; word++) {
      uint bits = mask[word];
      while (bits != 0u) {
        int bit = findLSB(bits);
        bits &= ~(1u << uint(bit));
        directLight += environmentLight(uint(bit + word * 32), position, normal, ao, dx, dy, keyShadow);
      }
    }
  }
#endif
  light = directLight * keyShadow;
  if (specularLobes) {
    directSpecular *= keyShadow;
    lightVisible *= keyShadow;
  }
  float bakedScale = LightEnv.sLightEnvEnlightenIntensity;
  specular = vec3(0.0);
#if CIN_LIGHTING
  {
    float cin = cinShadow(position);
    light *= LightCin.sLightCinLightEnvIntensity;
    if (specularLobes) {
      directSpecular *= LightCin.sLightCinLightEnvIntensity;
      lightVisible *= LightCin.sLightCinLightEnvIntensity;
    }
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
  }
#endif
#if ENLIGHTEN
  light += enlighten(normal, ao * bakedScale);
#else
  light += ambient(normal) * (ao * bakedScale);
#endif
#if LIGHTMAP
  light += lightmap(normal) * (ao * keyShadow);
#endif
#if ENLIGHTEN
  light += ambientLight.xyz * ao;
#endif
  if (specularLobes) {
    Specular b = lit;
    float environment = environmentSpecular(m.gloss, b.ndv);
    specular = directSpecular;
#if ENLIGHTEN
    specular += enlightenSpecular(b) * (ao * bakedScale);
#endif
#if LIGHTMAP
    specular += lightmapSpecular(b, environment) * (ao * keyShadow);
#endif
#if !ENLIGHTEN
    specular += ambient(reflect(-toEye, normal)) * environment * (ao * bakedScale);
#else
    specular += environment * ao * ambientSpecular.xyz;
#endif
  }
}
