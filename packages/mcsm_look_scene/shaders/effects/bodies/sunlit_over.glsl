// What the water, the glass and the mirroring sets of a scene with a look's own
// light read of the scene that is drawn already (mcsm_look's look_over.dart,
// whose order a test keeps equal). It needs sunlit.glsl.
uniform texture2D over_behind;
uniform sampler s5;
#define over_behind_S s5
uniform texture2D over_ground;

uniform SunlitView {
  // The camera in the Telltale frame. xyz its place and w the seconds of the
  // scene
  vec4 eye;
  // xyz the axes to the right and up times the tangent of half the view, w the
  // size of the frame in pixels
  vec4 right;
  vec4 up;
  // xyz the axis ahead, w the steps of a ray, 0 without reflections
  vec4 ahead;
  // x the near plane, y the far one, z the depth at which the water hides its
  // ground as a factor and w the time's factor of the web of light
  vec4 planes;
  // rgb the factors of the water's colour and w the strength of the web of
  // light on the ground
  vec4 water;
  // x the cells of that web per unit of length and y the factor of the light
  // that deep water sends back
  vec4 web;
}
seen;

// The way along the view to the opaque scene at the place [at] of the frame.
float groundAt(vec2 at) {
  ivec2 size = textureSize(over_ground, 0);
  float d = texelFetch(over_ground, clamp(ivec2(at * vec2(size)), ivec2(0), size - 1), 0).x;
  return seen.planes.x * seen.planes.y / max(seen.planes.x + (1.0 - d) * (seen.planes.y - seen.planes.x), 0.0001);
}

// The opaque scene at the place [at] in linear light, from the mip [level].
vec3 behindAt(vec2 at, float level) {
  return toLight(textureLod(sampler2D(over_behind, over_behind_S), at, level).rgb);
}

// The place of a point or of a direction in clip space, its depth in z.
vec3 clipOf(vec3 v) {
  vec3 r = seen.right.xyz, u = seen.up.xyz;
  return vec3(dot(v, r) / dot(r, r), dot(v, u) / dot(u, u), dot(v, seen.ahead.xyz));
}

vec2 screenOf(vec2 ndc) { return ndc * vec2(0.5, -0.5) + 0.5; }

// The sky's meshes stand 300 metres away and farther.
const float OVER_SKY = 300.0;

// The light that comes to [from] from the direction [to] out of the drawn
// scene, and its share in w. The ray runs through the depth of the opaque scene
// in equal steps of the screen, as in post/mirror_trace.frag. [blur] is the
// tangent of the lobe and [side] the side that mirrors. What lies in its plane
// or behind it is no hit. A ray at a flat angle would else meet its own wall,
// in one texel and not in the next.
vec4 mirrorOver(vec3 from, vec3 to, vec3 side, float blur, float factor) {
  int steps = int(seen.ahead.w * factor);
  if (steps <= 0) return vec4(0.0);
  vec3 a = clipOf(from - seen.eye.xyz), d = clipOf(to);
  // A ray towards the camera would show the near sides of things in the place
  // of the far ones.
  float back = 1.0 - smoothstep(0.1, 0.5, -d.z);
  if (a.z <= 0.0 || back <= 0.0) return vec4(0.0);
  bool away = d.z > 0.001;
  vec3 e = away ? d : a + d * ((a.z - min(0.2, 0.5 * a.z)) / max(-d.z, 0.001));
  // The place on the screen and 1 over the depth are linear along the ray.
  vec3 p = vec3(a.xy, 1.0) / a.z, q = vec3(e.xy / e.z, away ? 0.0 : 1.0 / e.z);
  vec2 go = q.xy - p.xy;
  vec2 room = (1.0 - sign(go) * p.xy) / (abs(go) + 1e-6);
  float last = clamp(min(room.x, room.y), 0.0, 1.0);
  float before = 0.0, depthBefore = a.z;
  bool hidden = false;
  vec2 at = vec2(0.0);
  float share = 0.0, way = 0.0;
  for (int i = 0; i < steps; i++) {
    float s = last * (float(i) + 0.75) / float(steps);
    vec3 m = mix(p, q, s);
    float there = 1.0 / max(m.z, 1e-5), found = groundAt(screenOf(m.xy));
    float thick = clamp(0.1 * found - 0.5, 0.5, 4.0);
    vec3 at3 = seen.eye.xyz + (seen.ahead.xyz + seen.right.xyz * m.x + seen.up.xyz * m.y) * found;
    if (there <= found || dot(at3 - from, side) < 0.02 + 0.004 * found) {
      hidden = false;
    } else if (found <= min(depthBefore, there) - thick) {
      hidden = true;
    } else if (!hidden) {
      float low = before, high = s;
      for (int k = 0; k < 5; k++) {
        float middle = 0.5 * (low + high);
        vec3 h = mix(p, q, middle);
        if (1.0 / max(h.z, 1e-5) > groundAt(screenOf(h.xy))) high = middle;
        else low = middle;
      }
      m = mix(p, q, high);
      at = screenOf(m.xy);
      share = back;
      way = abs(1.0 / max(m.z, 1e-5) - a.z);
      break;
    }
    before = s;
    depthBefore = there;
  }
  if (share <= 0.0) {
    // The ray leaves the frame. What it would meet beyond the edge is taken
    // for more of what is at the edge, the longer the way the less.
    vec3 end = mix(p, q, last);
    float beyond = 0.5 * distance(q.xy, end.xy);
    at = screenOf(end.xy);
    share = hidden ? 0.0 : back * exp(-2.0 * beyond) * (last < 1.0 && groundAt(at) < OVER_SKY ? 0.5 : 1.0);
    way = 100.0;
  }
  float height = seen.up.w, lobe = blur * way / max(a.z + way, 0.1) * 0.5 * height / length(seen.up.xyz);
  // What is close to the edge fades, as it goes there with a moving camera.
  vec2 edge = smoothstep(vec2(0.0), vec2(0.04), at) * smoothstep(vec2(0.0), vec2(0.04), 1.0 - at);
  return vec4(behindAt(at, clamp(log2(max(lobe, 1.0)), 0.0, 4.0)), share * mix(0.35, 1.0, edge.x * edge.y));
}

// The values of a set that draws over the opaque scene, in the members of
// SunlitValues (mcsm_look's OverMembers, whose layout a test keeps equal).
struct OverWater {
  float depth;
  float waves;
  float scale;
  float refraction;
  float glitter;
  float roughness;
  float texel;
  float deep;
  // Flowing water, whose texture shows its streaks
  bool streams;
};

OverWater overWater() {
  uint a = uint(materialRow(M_FOG_PARAMS).z), b = uint(materialRow(M_FOG_PARAMS).w), c = uint(materialRow(M_DIFFUSE_COLOR).w);
  OverWater v;
  v.depth = float(a & 255u) / 255.0 * 32.0;
  v.waves = float((a >> 8u) & 255u) / 255.0 * 4.0;
  v.scale = float((a >> 16u) & 127u) / 127.0 * 4.0;
  v.refraction = float(b & 255u) / 255.0;
  v.glitter = float((b >> 8u) & 127u) / 127.0 * 16.0;
  v.roughness = float((b >> 15u) & 255u) / 255.0;
  v.texel = float(c & 255u) / 255.0;
  v.deep = float((c >> 8u) & 255u) / 255.0;
  v.streams = (c & 65536u) != 0u;
  return v;
}
