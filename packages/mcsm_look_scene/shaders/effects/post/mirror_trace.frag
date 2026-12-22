#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The rays of a look's reflections on a coarse grid of the screen. A ray
// leaves the nearest surface, a pane or the water of depth/mirror.frag or the
// opaque scene, by the side of its block and runs through the depth of the
// opaque scene in equal steps of the screen. A crossing is refined by
// halving. The target receives the length of the ray, its share of the
// reflection, the depth of the surface that it leaves, below 0 for water and
// a pane, and the least mip of the light. A ray that ends at the painted sky
// gets a great length, one that got out of sight a length below 0 and one
// towards the camera no share. The surface
// shows the look's own sky for the rest of the share.
precision highp float;

#include "bodies/buffer_camera.glsl"

layout(constant_id = 0) const float STEPS = 0.0;

uniform texture2D depth;
uniform texture2D normals;
uniform texture2D panes;
uniform texture2D marks;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 ray;

// The sky's meshes stand 300 metres away and farther.
const float SKY = 300.0;

float depthAt(vec2 at) {
  ivec2 size = textureSize(depth, 0);
  return texelFetch(depth, clamp(ivec2(at * vec2(size)), ivec2(0), size - 1), 0).x * Camera.sCameraFar;
}

vec2 screen(vec2 clip) {
  return clip * vec2(0.5, -0.5) + 0.5;
}

// The camera's axis to the right for 0, up for 1 and backwards for 2.
vec3 viewRow(int i) {
  return vec3(Camera.sViewMatrix[0][i], Camera.sViewMatrix[1][i], Camera.sViewMatrix[2][i]);
}

// The camera's ray through the place [at] of the screen, 1 long along the view
vec3 through(vec2 at) {
  vec2 ndc = vec2(at.x * 2.0 - 1.0, 1.0 - at.y * 2.0);
  return viewRow(0) * (ndc.x / Camera.sProjectionMatrix[0].x) + viewRow(1) * (ndc.y / Camera.sProjectionMatrix[1].y) - viewRow(2);
}

// Whether the last frame marked the surface at the place [at] and the depth
// [z] as one that mirrors. One that it did not show counts as marked.
bool marked(vec2 at, float z) {
  vec4 was = Camera.sPrevViewProjectionMatrix * vec4(Camera.sCameraPosition + through(at) * z, 1.0);
  vec2 place = screen(was.xy / max(was.w, 0.001));
  if (was.w <= 0.0 || any(greaterThan(abs(place - 0.5), vec2(0.5)))) return true;
  ivec2 size = textureSize(marks, 0);
  return texelFetch(marks, min(ivec2(place * vec2(size)), size - 1), 0).x > 0.0;
}

// The way along the ray from [a] in the direction [d], both in clip space, to
// its place [at] on the screen, by the axis on which it moves most.
float wayTo(vec2 at, vec4 a, vec4 d) {
  vec2 move = d.xy - d.w * at, start = at * a.w - a.xy;
  return max(abs(move.x) > abs(move.y) ? start.x / move.x : start.y / move.y, 0.0);
}

void main() {
  ray = vec4(0.0);
  ivec2 here = ivec2(gl_FragCoord.xy);
  vec4 pane = texelFetch(panes, here, 0);
  ivec2 full = ivec2((vec2(here) + 0.5) * vec2(textureSize(depth, 0)) / vec2(textureSize(panes, 0)));
  float z = texelFetch(depth, full, 0).x * Camera.sCameraFar;
  vec3 side;
  // The place of the depth that was read, which is not the pixel's centre.
  vec2 at = (vec2(full) + 0.5) / vec2(textureSize(depth, 0));
  vec3 right = viewRow(0), up = viewRow(1), forward = -viewRow(2);
  bool paned = pane.w > 0.0 && pane.w < z;
  if (paned) {
    z = pane.w;
    side = normalize(pane.xyz);
    at = uv.xy;
  } else {
    if (z >= SKY || !marked(at, z)) return;
    vec2 e = texelFetch(normals, full, 0).xy * 4.0 - 2.0;
    float f = dot(e, e);
    vec3 n = vec3(e * sqrt(max(1.0 - f * 0.25, 0.0)), 1.0 - f * 0.5);
    side = normalize(n.x * right + n.y * up - n.z * forward);
  }
  vec3 way = through(at);
  vec3 to = reflect(normalize(way), side);
  vec3 from = Camera.sCameraPosition + way * z + side * (0.01 + 0.002 * z);
  ray.z = paned ? -z : z;

  vec4 a = Camera.sViewProjectionMatrix * vec4(from, 1.0);
  vec4 d = Camera.sViewProjectionMatrix * vec4(to, 0.0);
  // A ray towards the camera would show the near sides of things in the
  // place of the far ones.
  float back = 1.0 - smoothstep(0.1, 0.5, -d.w);
  if (a.w <= 0.0 || back <= 0.0) return;
  // The place on the screen and 1 over the depth are linear along the ray on
  // the screen. The far end is the vanishing point of the ray, or a place
  // just before the camera.
  bool away = d.w > 0.001;
  vec4 e = away ? d : a + d * ((a.w - min(0.2, 0.5 * a.w)) / max(-d.w, 0.001));
  vec3 p = vec3(a.xy, 1.0) / a.w;
  vec3 q = vec3(e.xy / e.w, away ? 0.0 : 1.0 / e.w);
  vec2 go = q.xy - p.xy;
  vec2 room = (1.0 - sign(go) * p.xy) / (abs(go) + 1e-6);
  float last = clamp(min(room.x, room.y), 0.0, 1.0);
  float before = 0.0, depthBefore = a.w;
  // Whether the ray is behind a thing that it does not meet. What it meets
  // out of sight is unknown. A thing behind which it comes out does not count
  // for this reason, not before a step sees the ray in front of one again.
  bool hidden = false;
  // The waves of water hide thin things. Its rays take fewer steps and
  // end where they get out of sight.
  bool water = paned && side.y > 0.7;
  int steps = int(water ? STEPS * 0.75 : STEPS);
  for (int i = 0; i < steps; i++) {
    float s = last * (float(i) + 0.75) / float(steps);
    vec3 at = mix(p, q, s);
    float there = 1.0 / max(at.z, 1e-5);
    float seen = depthAt(screen(at.xy));
    // How far behind its front a thing is taken for solid. Blocks are thick.
    // A character near the camera is not, whose colours would smear.
    float thick = clamp(0.1 * seen - 0.5, 0.5, 4.0);
    if (there <= seen) {
      hidden = false;
    } else if (seen <= min(depthBefore, there) - thick) {
      hidden = true;
      if (water) break;
    } else if (!hidden) {
      float low = before, high = s, near = depthBefore;
      for (int k = 0; k < 5; k++) {
        float middle = 0.5 * (low + high);
        vec3 middleAt = mix(p, q, middle);
        float reach = 1.0 / max(middleAt.z, 1e-5), found = depthAt(screen(middleAt.xy));
        if (reach > found) {
          high = middle;
          seen = found;
        } else {
          low = middle;
          near = reach;
        }
      }
      at = mix(p, q, high);
      there = 1.0 / max(at.z, 1e-5);
      if (seen > min(near, there) - thick) {
        // A little farther than the thing, as the copy has the ground below
        // the water right beside the foot of it.
        ray.x = min(wayTo(at.xy, a, d), 2000.0) + 0.01 * z;
        ray.y = back;
        return;
      }
    }
    before = s;
    depthBefore = there;
  }
  vec3 end = mix(p, q, last);
  // What the ray would meet beyond the edge of the screen is taken for more
  // of what is seen at the edge, the longer the way the less.
  float beyond = 0.5 * distance(q.xy, end.xy);
  bool stops = last < 1.0 && depthAt(screen(end.xy)) < SKY;
  ray.x = stops ? min(wayTo(end.xy, a, d), 4000.0) : 4000.0;
  ray.y = back * exp(-2.0 * beyond);
  ray.w = min(6.0 * beyond, 4.0);
  // Lost: out of sight at its end or beyond the edge of the screen.
  if (hidden || beyond > 0.01) ray.x = -ray.x;
}
