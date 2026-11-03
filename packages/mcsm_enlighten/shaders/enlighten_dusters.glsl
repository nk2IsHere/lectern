// The GPU duster pass of Minecraft2.exe's Enlighten update (formats/s2/
// enlighten.md "Visibility"), translated from its CS_EnlightenMakeDusters_*
// programs operation by operation: each input point, moved into the world,
// is tested against the shadowed light's moment shadow map (Hamburger
// four-moment reconstruction, sampled at mip 3), and every visible point
// sets its bit in one u32 per 32 points. Included by the point and spot
// entries, which define LIGHT_SPOT or not (the directional program is the
// point one).
layout(local_size_x = 32) in;

uniform DusterParams {
  vec4 world[3];     // the system's input points to world (3 × 4 rows)
  vec4 face[16];     // the shadow projections: point lights 4 faces × 4 rows, spot the first
  vec4 spot_dir;     // xyz: the spot's axis
  vec4 light_pos;    // xyz: the light's position
  vec4 atlas;        // the shadow map region: scale xy, offset zw
  vec4 range;        // w: 1 / radius
  vec4 cone;         // w: the spot's cosine cut-off
  vec4 moments;      // x: light-bleeding reduction, y: moment bias, z: depth bias
  uvec4 counts;      // x: the shadow map layer, y: the input points
} params;

layout(std430) readonly buffer Points {
  vec4 values[];     // per point: position (w 1), normal
} points;

layout(std430) writeonly buffer Visibility {
  uint words[];
} visibility;

uniform sampler2DArray moment_map;

shared uint group_bits;

// The moment reconstruction of both programs, from the region uv, the
// point's projected depth and the moments sampled there.
float shadowed(vec3 p) {
  vec4 r2 = textureLod(moment_map, vec3(p.xy, float(params.counts.x)), 3.0);
  r2 = r2 + vec4(-0.0359559990465641, 0.0, 0.0, 0.0);
  vec4 r3;
  r3.x = dot(r2, vec4(0.22277399897575378, 0.07719700038433075, 0.7926989793777466, 0.03194199874997139));
  r3.y = dot(r2, vec4(0.1549679934978485, 0.13946300745010376, 0.7963420152664185, -0.17228199541568756));
  r3.z = dot(r2, vec4(0.1451990008354187, 0.21201999485492706, 0.7258689999580383, -0.27580100297927856));
  r3.w = dot(r2, vec4(0.16312700510025024, 0.25914299488067627, 0.6539090275764465, -0.33761298656463623));
  bool valid = r3.x >= 9.999999974752427e-07;
  r2 = vec4(0.5) - r3;
  r2 = vec4(params.moments.y) * r2 + r3;
  float z = p.z - params.moments.z;
  vec4 r4;
  r4.xyz = -r2.xxy * r2.yxy + r2.zyw;
  r4.w = -r4.x;
  float d = dot(r4.wz, r4.xy);
  float inv = 1.0 / r4.y;
  float a = inv * r4.x;
  float b = -r2.x + z;
  float c = a * b + r2.y;
  c = z * z - c;
  float e = r4.y / d;
  r4.y = e * c;
  float f = a * r4.y;
  r4.x = b * inv - f;
  float g = dot(r4.xy, r2.xy);
  g = -g + 1.0;
  float h = r4.x / r4.y;
  g = g / r4.y;
  float hh = h * h;
  g = hh * 0.25 - g;
  g = sqrt(g);
  float z1 = h * -0.5 - g;
  float z2 = h * -0.5 + g;
  bool lt2 = z2 < z;
  bool lt1 = z1 < z;
  vec4 s3 = vec4(z, z1, 0.0, 1.0);
  vec4 w = lt1 ? s3 : vec4(0.0);
  w = lt2 ? vec4(z1, z, 1.0, 1.0) : w;
  float k = z2 + w.x;
  k = k * r2.x;
  k = w.x * z2 - k;
  k = r2.y + k;
  float m = z2 - w.y;
  float n = -z1 + z;
  m = n * m;
  m = k / m;
  m = clamp(w.w * m + w.z, 0.0, 1.0);
  m = -m + 1.0;
  m = m - params.moments.x;
  float l = -params.moments.x + 1.0;
  m = clamp(m / l, 0.0, 1.0);
  return valid ? m : 0.0;
}

void main() {
  if (gl_LocalInvocationID.x == 0u) group_bits = 0u;
  barrier();
  uint id = gl_GlobalInvocationID.x;
  if (id < params.counts.y) {
    vec3 q = points.values[2u * id].xyz;
    vec3 wp = vec3(dot(q, params.world[0].xyz), dot(q, params.world[1].xyz), dot(q, params.world[2].xyz))
        + vec3(params.world[0].w, params.world[1].w, params.world[2].w);
    vec3 d = -wp + params.light_pos.xyz;
    float dd = dot(d, d);
    float vis = 0.0;
    if (dd * (params.range.w * params.range.w) < 1.0) {
      float rs = inversesqrt(dd);
#ifdef LIGHT_SPOT
      vec3 n = rs * d;
      if (!(0.0 >= dot(n, params.spot_dir.xyz) - params.cone.w)) {
        vec4 r = -d.y * params.face[1];
        r = -d.x * params.face[0] + r;
        r = -d.z * params.face[2] + r;
        r = r + params.face[3];
        r.w = max(r.w, 9.999999747378752e-05);
        vec3 p = r.xyz / r.w;
        p.xy = clamp(p.xy, 0.0, 1.0);
        p.xy = p.xy * params.atlas.xy + params.atlas.zw;
        vis = shadowed(p);
      }
#else
      vec4 n = rs * d.yzxy;
      float f0 = dot(-n.xy, vec2(-0.5773500204086304, 0.8164970278739929));
      float f1 = dot(-n.xy, vec2(-0.5773500204086304, -0.8164970278739929));
      float f2 = dot(-n.zw, vec2(-0.8164970278739929, 0.5773500204086304));
      float f3 = dot(-n.zw, vec2(0.8164970278739929, 0.5773500204086304));
      float top = max(f0, max(max(f3, f2), f1));
      vec4 s;
      int k;
      if (f0 == top) {
        s = vec4(params.atlas.xy * vec2(1.0, 0.5), params.atlas.xy * vec2(0.0, 0.5) + params.atlas.zw);
        k = 0;
      } else if (f1 == top) {
        s = vec4(params.atlas.xy * vec2(1.0, 0.5), params.atlas.z, params.atlas.w);
        k = 4;
      } else if (f2 == top) {
        s = vec4(params.atlas.x * 0.5, params.atlas.y, params.atlas.x * 0.5 + params.atlas.z, params.atlas.w);
        k = 8;
      } else {
        s = vec4(params.atlas.x * 0.5, params.atlas.y, params.atlas.z, params.atlas.w);
        k = 12;
      }
      vec4 r = -d.y * params.face[k + 1];
      r = -d.x * params.face[k] + r;
      r = -d.z * params.face[k + 2] + r;
      r = params.face[k + 3] + r;
      r.w = max(r.w, 9.999999747378752e-05);
      vec3 p = r.xyz / r.w;
      p.xy = clamp(p.xy, 0.0, 1.0);
      p.xy = p.xy * s.xy + s.zw;
      vis = shadowed(p);
#endif
    }
    if (0.009999999776482582 < vis) atomicAdd(group_bits, 1u << gl_LocalInvocationID.x);
  }
  barrier();
  if (gl_LocalInvocationID.x == 0u) visibility.words[gl_WorkGroupID.x] = group_bits;
}
