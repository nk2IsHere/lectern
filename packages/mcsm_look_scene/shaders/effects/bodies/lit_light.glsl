// The physically based light of a pixel over the lights of mesh_light.glsl.
// A light's value is the brightness of a white rough block that faces it, as
// in the shipped shading. The highlight has no division by pi for this
// reason. The diffuse light keeps the shipped terms, which keep the balance
// of the scene.
struct LitSum {
  vec3 diffuse;
  vec3 specular;
};

// The highlight for light from [l] with the GGX distribution, Smith's height
// correlated visibility and Schlick's fresnel. The least width of the lobe
// stands for the size of the light.
vec3 litHighlight(LitMaterial m, vec3 v, vec3 l) {
  float nl = dot(m.normal, l);
  if (nl <= 0.0) return vec3(0.0);
  float a = max(m.roughness * m.roughness, 0.04);
  float a2 = a * a;
  vec3 h = normalize(v + l);
  float nv = max(dot(m.normal, v), 0.0001);
  float nh = clamp(dot(m.normal, h), 0.0, 1.0), vh = clamp(dot(v, h), 0.0, 1.0);
  float d = (nh * a2 - nh) * nh + 1.0;
  float sum = nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2);
  float f = exp2((-5.55473 * vh - 6.98316) * vh);
  vec3 fresnel = m.f0 + (1.0 - m.f0) * f;
  return fresnel * (m.gleam * min(a2 / (d * d) * 0.5 / max(sum, 0.00001) * nl, 64.0));
}

// The share of the reflected sky at this angle, Karis's fit of the
// integrated BRDF.
vec3 litReflectance(vec3 f0, float roughness, float nv) {
  vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
  float a = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
  vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
  // A black metal has no reflection at the edge either.
  return f0 * ab.x + ab.y * clamp(20.0 * f0, 0.0, 1.0);
}

float litNoise(vec2 cell) {
  return fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.547);
}

// The light that a surface of [roughness] reflects from direction [r], as a
// factor of the ambient light at the surface. It has a sky above, a bright
// band at the horizon and a ground. A smooth surface also shows a skyline of
// blocks and blocky clouds, which give a flat side of metal or glass a
// reflection that moves with the camera.
vec3 litSky(vec3 r, float roughness) {
  float soft = 0.02 + roughness * 0.8;
  vec3 sky = mix(Scene.lookHorizon.rgb, Scene.lookZenith.rgb, smoothstep(0.0, 0.5 + roughness * 0.5, r.y));
  float clear = Scene.lookSurface.z * (1.0 - smoothstep(0.15, 0.6, roughness));
  if (clear > 0.0) {
    float edge = 0.005 + roughness * roughness;
    vec2 a = abs(r.xz);
    float side = max(max(a.x, a.y), 0.001);
    vec2 cloud = floor(r.xz / max(r.y, 0.05) * 1.5);
    float white = step(0.62, litNoise(cloud)) * smoothstep(0.15, 0.4, r.y);
    sky = mix(sky, Scene.lookHorizon.rgb * 1.15, white * clear * 0.6);
    // The direction on the four sides of a cube, cut into columns.
    float along = a.x > a.y ? r.z / side + sign(r.x) * 4.0 : r.x / side + sign(r.z) * 12.0;
    float column = floor(along * 9.0);
    float top = 0.6 * litNoise(vec2(column, 7.0)) * litNoise(vec2(floor(column / 4.0), 3.0)) - 0.03;
    float built = 1.0 - smoothstep(top - edge, top + edge, r.y / side);
    vec3 wall = Scene.lookGround.rgb * (0.4 + 0.9 * litNoise(vec2(column, floor(r.y / side * 9.0))));
    sky = mix(sky, wall, built * clear);
  }
  return mix(Scene.lookGround.rgb, sky, smoothstep(-soft, soft, r.y));
}

// The place at which [position] reads the shadow of the key light. The blocky
// style reads one place for each cell of a grid in the world. The place is
// half a cell above the surface, as a place on it would be in its shadow.
vec3 litShadowPlace(vec3 position) {
  float cells = Scene.lookLight.w;
  if (cells <= 0.0) return position;
  return (floor(position * cells + shadowNormal * 0.5) + 0.5) / cells;
}

float litEdge(float shadow) {
  return clamp((shadow - 0.5) * Scene.lookLight.z + 0.5, 0.0, 1.0);
}

void litKey(LitMaterial m, vec3 position, vec3 toEye, vec3 toX, vec3 toY, float ao,
            inout float keyShadow, inout LitSum sum) {
  vec3 l = LightEnv.sLightEnvKeyDirection;
  vec3 at = litShadowPlace(position);
  float shadow = litEdge(cascadeShadow(at, at + toX, at + toY));
  float strength = LightEnv.sLightEnvKeyShadowModulatedIntensity;
  if (strength > 0.0) {
    float facing = clamp(dot(l, shadowNormal), 0.0, 1.0);
    keyShadow = min(exp2(log2(max(facing * (shadow - 1.0) + 1.0, 0.00001)) * strength), 1.0);
    shadow = 1.0;
  }
  float visible = LightEnv.sKeyLightHBAOParam * (min(ao, shadow) - shadow) + shadow;
  vec3 colour = LightEnv.sLightEnvKeyColor;
  colour = mix(colour, vec3(dot(colour, vec3(0.3, 0.59, 0.11))), Scene.lookSurface.w);
  vec3 light = colour * (LightEnv.sLightEnvKeyDiffuseIntensity * Scene.lookLight.x);
  float facing = clamp(dot(l, m.normal), 0.0, 1.0);
  float wrap = clamp(facing * LightEnv.sLightEnvKeyWrap.x + LightEnv.sLightEnvKeyWrap.y, 0.0, 1.0);
  sum.diffuse += m.diffuse * light * (wrap * visible);
  // A relief must not light a texel of a side that faces away.
  float front = smoothstep(0.0, 0.1, dot(l, shadowNormal));
  sum.specular += litHighlight(m, toEye, l) * light * (visible * front * Scene.lookHorizon.w);
  float through = max(m.through.r, max(m.through.g, m.through.b));
  if (through > 0.0) {
    // The block itself keeps the light from its far side. The place of its
    // near side is in the sun when the leaf is.
    vec3 near = position + l * 0.75;
    float sunny = cascadeShadow(near, near + toX, near + toY);
    float behind = clamp(-dot(l, shadowNormal), 0.0, 1.0);
    float glare = clamp(dot(toEye, -normalize(l + m.normal * 0.3)), 0.0, 1.0);
    glare *= glare;
    sum.diffuse += m.through * light * (sunny * Scene.lookGround.w * (0.3 + 0.5 * behind + 1.5 * glare * glare));
  }
}

// One local light, whose terms are those of mesh_light's environmentLight.
void litLocal(uint i, LitMaterial m, vec3 position, vec3 toEye, vec3 toX, vec3 toY,
              float ao, inout float keyShadow, inout LitSum sum) {
  vec4 head = uintBitsToFloat(LightEnvDataHigh.sLightEnvPositionData[int(i)]);
  uint shape = LightEnvDataHigh.sLightEnvPositionData[int(i)].w;
  vec3 toLight = head.xyz - position;
  float d2 = dot(toLight, toLight), invRadius = lo16(shape);
  if (d2 * invRadius * invRadius >= 1.0) return;
  bool spot = invRadius < 0.0;
  float rd = inversesqrt(d2);
  vec3 l = rd * toLight;
  float cone = 1.0;
  if (spot) {
    uint w = LightEnvDataHigh.sLightEnvDirectionData[int(i)].w;
    vec3 axis = uintBitsToFloat(LightEnvDataHigh.sLightEnvDirectionData[int(i)]).xyz;
    float c = clamp(hi16(w) * (dot(-l, axis) - lo16(w)), 0.0, 1.0);
    cone = c * c;
  }
  if (cone <= 0.0) return;
  float falloff = exp2(log2(1.0 - min(abs(invRadius) * d2 * rd, 1.0)) * hi16(shape));
  uvec4 info = LightEnvDataHigh.sLightEnvShadowViewportData[int(i)];
  vec3 gobo = vec3(1.0);
  float shadow = 1.0;
  if (int(info.z) != 65535) {
    Projection p = projection(i, info, l, spot);
    vec4 from = vec4(-toLight, 1.0);
    float iw = 1.0 / max(dot(from, p.w), 0.0001);
    vec2 at = vec2(dot(from, p.u), dot(from, p.v)) * iw;
    vec4 fx = vec4(toX - toLight, 1.0), fy = vec4(toY - toLight, 1.0);
    vec2 gx = vec2(dot(fx, p.u), dot(fx, p.v)) / max(dot(fx, p.w), 0.0001) - at;
    vec2 gy = vec2(dot(fy, p.u), dot(fy, p.v)) / max(dot(fy, p.w), 0.0001) - at;
    uint goboLayer = (info.z >> 8) & 0xffu;
    if (goboLayer != 255u) {
      gobo = textureGrad(sampler2DArray(Sampler_sLightEnvShadowGoboMap, Sampler_sLightEnvShadowGoboMap_S),
                         vec3(at, float(goboLayer)), gx, gy).rgb;
    }
    uint layer = info.z & 0xffu;
    if (layer != 255u) {
      vec2 atlas = clamp(at, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
      vec4 stored = textureGrad(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S),
                                vec3(atlas, float(layer)), gx * p.atlas.xy, gy * p.atlas.xy);
      shadow = envShadow(stored, dot(from, p.depth) * iw);
    }
    float keyStrength = hi16(info.w);
    if (keyStrength > 0.0) {
      float facing = clamp(falloff * cone * dot(l, shadowNormal), 0.0, 1.0);
      keyShadow = min(exp2(log2(max(facing * (shadow - 1.0) + 1.0, 0.00001)) * keyStrength), keyShadow);
      shadow = 1.0;
    }
  }
  float aoFlag = (info.w & 0x100u) != 0u ? 1.0 : 0.0;
  float visible = aoFlag * (min(ao, shadow) - shadow) + shadow;
  if (visible <= 0.0) return;
  uvec4 c = LightEnvDataHigh.sLightEnvColorData[int(i)];
  vec3 colour = unpackUnorm4x8(c.x).rgb;
  vec3 light = colour * colour * gobo * (lo16(c.z) * visible * falloff * cone * Scene.lookLight.y);
  float wrap = clamp(clamp(dot(l, m.normal), 0.0, 1.0) * lo16(c.w) + hi16(c.w), 0.0, 1.0);
  sum.diffuse += m.diffuse * light * wrap;
  sum.specular += litHighlight(m, toEye, l) * light * Scene.lookHorizon.w;
  sum.diffuse += m.through * light * (0.3 * Scene.lookGround.w);
}

LitSum litPixel(LitMaterial m, vec3 position, vec3 flatNormal, vec3 toEye) {
  LitSum sum = LitSum(vec3(0.0), vec3(0.0));
  float ao = ambientOcclusion(gl_FragCoord.xy);
  vec3 toX = dFdxCoarse(position), toY = dFdyCoarse(position);
  float keyShadow = 1.0;
  if (FEATURE(ENV_KEY_LIGHT)) litKey(m, position, toEye, toX, toY, ao, keyShadow, sum);
  vec2 depthParameters = texelFetch(sLightEnvDepthParameters, 0).xy;
  float slice = min(max(log2(depth.w) * depthParameters.x + depthParameters.y, 0.0), 16.0);
  ivec3 cell = ivec3(ivec2(gl_FragCoord.xy) >> 5, int(slice));
  uvec4 mask = texelFetch(Sampler_sLightGrid, cell, 0) & LightEnv.sLightEnvValidLightMask;
  for (int word = 0; word < 4; word++) {
    uint bits = mask[word];
    while (bits != 0u) {
      int bit = findLSB(bits);
      bits &= ~(1u << uint(bit));
      litLocal(uint(bit + word * 32), m, position, toEye, toX, toY, ao, keyShadow, sum);
    }
  }
  sum.diffuse *= keyShadow;
  sum.specular *= keyShadow;

  // The light of the surroundings reads the side of the block without its
  // relief.
  float scale = LightEnv.sLightEnvEnlightenIntensity;
#if ENLIGHTEN
  vec3 around = enlighten(flatNormal, scale) + ambientLight.xyz;
#else
  vec3 around = ambient(flatNormal) * scale;
#endif
#if LIGHTMAP
  around += lightmap(flatNormal) * keyShadow;
#endif
  around *= Scene.lookAmbient.rgb;
  sum.diffuse += (m.diffuse + m.through * 0.25) * around * ao;

  // A smooth side reflects as a whole. Facets of a relief would break its
  // reflection into single texels of sky and ground.
  vec3 side = normalize(mix(flatNormal, m.normal, m.roughness * 0.6));
  float nv = clamp(dot(side, toEye), 0.0, 1.0);
  float grey = dot(around, vec3(0.3, 0.59, 0.11));
  vec3 sky = litSky(reflect(-toEye, side), m.roughness) * mix(vec3(grey), around, 0.5);
  sum.specular += litReflectance(m.f0, m.roughness, nv) * sky * (ao * m.polish * Scene.lookZenith.w);
  return sum;
}
