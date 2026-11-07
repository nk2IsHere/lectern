// The Mesh framework with ENV_LIGHTING: the clustered light loop on top of the
// simple form. A readable draft, still on the exe's buffers.
#define CAMERA(i) uintBitsToFloat(cb0.data[i])
#define SCENE(i) uintBitsToFloat(cb1.data[i])
#define OBJECT(i) uintBitsToFloat(cb2.data[i])
#define MATERIAL_BASE(i) uintBitsToFloat(cb3.data[i])
#define MATERIAL_MAIN(i) uintBitsToFloat(cb4.data[i])
#define LIGHT_ENV(i) uintBitsToFloat(cb5.data[i])
#define LIGHT_U(i) cb6.data[i]
#define LIGHT_F(i) uintBitsToFloat(cb6.data[i])

float lo16(uint v) { return unpackHalf2x16(v).x; }
float hi16(uint v) { return unpackHalf2x16(v >> 16).x; }
vec4 row(uint a, uint b) { return vec4(lo16(a), hi16(a), lo16(b), hi16(b)); }

struct SurfaceIn {
  vec2 uv0;
  vec3 reflection;
};

struct SurfaceOut {
  vec3 albedo;
  vec3 emissive;
};

// The material: diffuse plus a sphere-mapped environment.
SurfaceOut surface(SurfaceIn s) {
  SurfaceOut o;
  vec3 diffuse = texture(sampler2D(Sampler_sMaterialInput3, s0), s.uv0).rgb;
  vec2 sphere = s.reflection.xy * 0.5 + 0.5;
  vec3 environment = texture(sampler2D(Sampler_sMaterialInput4, s1), sphere).rgb;
  o.albedo = MATERIAL_BASE(0).x * environment + diffuse;
  o.emissive = MATERIAL_MAIN(1).xyz;
  return o;
}

float ambientOcclusion(vec2 fragCoord) {
  vec2 at = fragCoord * CAMERA(10).xy * CAMERA(11).xy;
  ivec2 i = ivec2(uvec2(max(at, vec2(0.0))));
  vec2 f = fract(at);
  float c00 = texelFetch(Sampler_HBAO, i, 0).w;
  float c10 = texelFetch(Sampler_HBAO, i + ivec2(1, 0), 0).w;
  float c01 = texelFetch(Sampler_HBAO, i + ivec2(0, 1), 0).w;
  float c11 = texelFetch(Sampler_HBAO, i + ivec2(1, 1), 0).w;
  return min(1.0 - mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y), 1.0);
}

vec3 enlighten(vec2 uv, vec3 normal, float scale) {
  vec4 direction = texture(sampler2DArray(Sampler_sEnlightenMap, s2), vec3(uv, 1.0));
  vec3 d = direction.xyz * 2.0 - 1.0;
  float wrap = (dot(normal, d) * 0.5 + 0.5) / max(direction.w, 0.0001);
  vec4 irradiance = texture(sampler2DArray(Sampler_sEnlightenMap, s2), vec3(uv, 0.0));
  return irradiance.rgb * irradiance.a * 8.0 * (scale * wrap);
}

vec3 fog(vec3 colour, vec3 toPixel) {
  vec3 fogColour = LIGHT_ENV(5).xyz;
  vec4 p = LIGHT_ENV(6);
  float h = clamp(toPixel.y * p.y, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * p.z : p.z;
  float distance = max(length(toPixel) - LIGHT_ENV(5).w, 0.0);
  float amount = max(exp2(-density * distance), p.x);
  return amount * (colour - fogColour) + fogColour;
}

// Moment shadow mapping (Hamburger four moments): the visibility at depth z.
float momentShadow(vec4 stored, float z, out bool valid) {
  vec4 m = stored + vec4(-0.035956, 0.0, 0.0, 0.0);
  vec4 q = vec4(
    m.x * 0.222774 + m.y * 0.077197 + m.z * 0.792699 + m.w * 0.031942,
    m.x * 0.154968 + m.y * 0.139463 + m.z * 0.796342 + m.w * -0.172282,
    m.x * 0.145199 + m.y * 0.21202 + m.z * 0.725869 + m.w * -0.275801,
    m.x * 0.163127 + m.y * 0.259143 + m.z * 0.653909 + m.w * -0.337613);
  valid = q.x >= 0.000001;
  vec4 b = mix(q, vec4(0.5), SCENE(4).x);
  z -= SCENE(4).y;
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
  float bleed = SCENE(3).z;
  return clamp((1.0 - s - bleed) / (1.0 - bleed), 0.0, 1.0);
}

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
  uvec4 a = LIGHT_U(int(i * 2u) + 512), b = LIGHT_U(int(i * 2u + 1u) + 512);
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
    p.u = SCENE(5);
    p.v = SCENE(6);
    p.w = SCENE(7);
  } else if (f1 == m) {
    p.atlas = vec4(xlo * S, xhi * H, ylo * S, yhi * S);
    p.depth = row(a.z, a.w);
    p.u = SCENE(8);
    p.v = SCENE(9);
    p.w = SCENE(10);
  } else if (f2 == m) {
    p.atlas = vec4(xlo * H, xhi * S, ylo * S + xlo * H, yhi * S);
    p.depth = row(b.x, b.y);
    p.u = SCENE(11);
    p.v = SCENE(12);
    p.w = SCENE(13);
  } else {
    p.atlas = vec4(xlo * H, xhi * S, ylo * S, yhi * S);
    p.depth = row(b.z, b.w);
    p.u = SCENE(14);
    p.v = SCENE(15);
    p.w = SCENE(16);
  }
  return p;
}

// One environment light on the pixel; keyShadow keeps the darkest key shadow.
vec3 environmentLight(uint i, vec3 position, vec3 normal, float ao,
                      vec3 dx, vec3 dy, inout float keyShadow) {
  uvec4 head = LIGHT_U(int(i));
  vec3 lightPos = LIGHT_F(int(i)).xyz;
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
    uint w = LIGHT_U(int(i) + 128).w;
    vec3 axis = LIGHT_F(int(i) + 128).xyz;
    float c = clamp(hi16(w) * (dot(-L, axis) - lo16(w)), 0.0, 1.0);
    cone = c * c;
  }
  if (!(cone > 0.0)) return vec3(0.0);
  float falloff = exp2(log2(1.0 - min(abs(invRadius) * distance, 1.0)) * hi16(head.w));
  float attenuation = falloff * cone;

  uvec4 info = LIGHT_U(int(i) + 384);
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
      gobo = textureGrad(sampler2DArray(Sampler_sLightEnvShadowGoboMap, s4),
                         vec3(uv, float(goboLayer)), gx, gy).rgb;
    }
    vec2 atlasUV = clamp(uv, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
    uint layer = info.z & 0xffu;
    if (layer != 255u) {
      vec4 stored = textureGrad(sampler2DArray(Sampler_sEVSMShadow0, s3),
                                vec3(atlasUV, float(layer)),
                                gx * p.atlas.xy, gy * p.atlas.xy);
      bool valid;
      float s = momentShadow(stored, z, valid);
      shadow = valid ? s : 0.0;
    }
    float keyStrength = hi16(info.w);
    if (keyStrength > 0.0) {
      float ndl = clamp(attenuation * dot(L, normal), 0.0, 1.0);
      float k = exp2(log2(ndl * (shadow - 1.0) + 1.0) * keyStrength);
      keyShadow = min(k, keyShadow);
      shadow = 1.0;
    }
  }

  float aoFlag = (info.w & 0x100u) != 0u ? 1.0 : 0.0;
  float visible = aoFlag * (min(ao, shadow) - shadow) + shadow;
  if (!(visible > 0.0)) return vec3(0.0);

  uvec4 c = LIGHT_U(int(i) + 256);
  vec3 colour = vec3(float(c.x & 0xffu), float((c.x >> 8) & 0xffu),
                     float((c.x >> 16) & 0xffu)) * 0.003921569;
  float ndl = clamp(dot(L, normal), 0.0, 1.0);
  float wrap = clamp(ndl * lo16(c.w) + hi16(c.w), 0.0, 1.0);
  return (colour * colour * gobo) * wrap * (lo16(c.z) * (visible * attenuation));
}

void shaderMain() {
  vec3 normal = normalize(psi6.xyz);
  vec3 toEye = normalize(CAMERA(8).xyz - psi7.xyz);
  float ao = ambientOcclusion(gl_FragCoord.xy);

  vec2 depth = texelFetch(sLightEnvDepthParameters, 0).xy;
  float slice = min(max(log2(psi5.w) * depth.x + depth.y, 0.0), 16.0);
  ivec3 cell = ivec3(ivec2(gl_FragCoord.xy) >> 5, int(slice));
  uvec4 mask = texelFetch(Sampler_sLightGrid, cell, 0) & cb5.data[24];

  vec3 dx = dFdxCoarse(psi7.xyz) + psi7.xyz;
  vec3 dy = dFdyCoarse(psi7.xyz) + psi7.xyz;
  vec3 lights = vec3(0.0);
  float keyShadow = 1.0;
  for (int word = 0; word < 4; word++) {
    uint bits = mask[word];
    while (bits != 0u) {
      int bit = findLSB(bits);
      bits &= ~(1u << uint(bit));
      lights += environmentLight(uint(bit + word * 32), psi7.xyz, normal, ao,
                                 dx, dy, keyShadow);
    }
  }

  vec3 light = lights * keyShadow
             + enlighten(psi3.zw, normal, ao * LIGHT_ENV(6).w)
             + psi1.xyz * ao;

  SurfaceIn s;
  s.uv0 = psi0.xy;
  s.reflection = reflect(-toEye, normal);
  SurfaceOut m = surface(s);

  vec3 colour = light * (m.albedo * OBJECT(8).xyz) + m.emissive;
  colour = fog(colour, psi7.xyz - CAMERA(8).xyz);

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * SCENE(0).xyz, SCENE(0).w);
  colour *= CAMERA(6).x;

  o0 = floatBitsToUint(vec4(min(colour, vec3(4.0)), 1.0));
}
