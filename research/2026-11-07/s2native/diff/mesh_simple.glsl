// The Mesh framework's simple form: HBAO, Enlighten, surface, fog, grading.
// A first readable draft, still on the exe's buffers.
#define CAMERA(i) uintBitsToFloat(cb0.data[i])
#define SCENE(i) uintBitsToFloat(cb1.data[i])
#define OBJECT(i) uintBitsToFloat(cb2.data[i])
#define MATERIAL_BASE(i) uintBitsToFloat(cb3.data[i])
#define MATERIAL_MAIN(i) uintBitsToFloat(cb4.data[i])
#define LIGHT_ENV(i) uintBitsToFloat(cb5.data[i])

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

// Bilinear ambient occlusion from the half-resolution HBAO target.
float ambientOcclusion(vec2 fragCoord) {
  vec2 at = fragCoord * CAMERA(10).xy * CAMERA(11).xy;
  ivec2 i = ivec2(uvec2(max(at, vec2(0.0))));
  vec2 f = fract(at);
  float c00 = texelFetch(Sampler_HBAO, i, 0).w;
  float c10 = texelFetch(Sampler_HBAO, i + ivec2(1, 0), 0).w;
  float c01 = texelFetch(Sampler_HBAO, i + ivec2(0, 1), 0).w;
  float c11 = texelFetch(Sampler_HBAO, i + ivec2(1, 1), 0).w;
  float bottom = mix(c00, c10, f.x);
  float top = mix(c01, c11, f.x);
  return min(1.0 - mix(bottom, top, f.y), 1.0);
}

// Enlighten's irradiance (RGBM ×8) with its dominant direction.
vec3 enlighten(vec2 uv, vec3 normal, float scale) {
  vec4 direction = texture(sampler2DArray(Sampler_sEnlightenMap, s2), vec3(uv, 1.0));
  vec3 d = direction.xyz * 2.0 - 1.0;
  float wrap = (dot(normal, d) * 0.5 + 0.5) / max(direction.w, 0.0001);
  vec4 irradiance = texture(sampler2DArray(Sampler_sEnlightenMap, s2), vec3(uv, 0.0));
  return irradiance.rgb * irradiance.a * 8.0 * (scale * wrap);
}

// Exponential height fog.
vec3 fog(vec3 colour, vec3 toPixel) {
  vec3 fogColour = LIGHT_ENV(5).xyz;
  vec4 p = LIGHT_ENV(6);
  float h = clamp(toPixel.y * p.y, -127.0, 127.0);
  float density = abs(h) > 0.000001 ? (1.0 - exp2(-h)) / h * p.z : p.z;
  float distance = max(length(toPixel) - LIGHT_ENV(5).w, 0.0);
  float amount = max(exp2(-density * distance), p.x);
  return amount * (colour - fogColour) + fogColour;
}

void shaderMain() {
  vec3 normal = normalize(psi6.xyz);
  vec3 toEye = normalize(CAMERA(8).xyz - psi7.xyz);

  float ao = ambientOcclusion(gl_FragCoord.xy);
  vec3 light = ao * psi1.xyz + enlighten(psi3.zw, normal, ao * LIGHT_ENV(6).w);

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
