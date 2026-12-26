#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The share of its surroundings that a place of the opaque scene sees, from the
// depth of the view. Corners, ledges and the ground around feet, grass and
// blocks see less. Each pixel takes two lines through the view with a turn of
// its own among 16, which post/view_occlusion_blur.frag puts together. The
// result is in x. The depth is in yz as a logarithm of 16 bits.
precision highp float;

uniform texture2D depth;

uniform ViewOcclusion {
  // xy the tangents of half the view and zw the size of the depth in pixels
  vec4 view;
  // x the reach in units of length, y the pixels of the view to a side of a
  // pixel here, z the largest reach in pixels and w the steps to each side
  vec4 reach;
  // x the units of length of a depth of 1, y the last level of the depth
  vec4 unit;
}
info;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

const float PI = 3.14159265;

// The place in the view at a pixel, or at the pixel near it that the level
// [level] of the depth keeps.
vec3 placeAt(ivec2 at, int level) {
  at = min(clamp(at, ivec2(0), ivec2(info.view.zw) - 1) >> level, textureSize(depth, level) - 1);
  float z = texelFetch(depth, at, level).r * info.unit.x;
  vec2 screen = (vec2(at << level) + 0.5) / info.view.zw * 2.0 - 1.0;
  return vec3(screen.x * info.view.x, -screen.y * info.view.y, 1.0) * z;
}

vec2 depthCode(float z) {
  float code = clamp(log2(1.0 + z) / 16.0, 0.0, 1.0) * 255.0;
  return vec2(floor(code) / 255.0, fract(code));
}

// The shorter way to a neighbour is on the same side as [p].
vec3 slope(vec3 p, vec3 before, vec3 after) {
  vec3 a = p - before, b = after - p;
  return abs(a.z) < abs(b.z) ? a : b;
}

void main() {
  ivec2 at = ivec2(gl_FragCoord.xy);
  vec3 p = placeAt(at, 0);
  color = vec4(1.0, depthCode(p.z), 1.0);
  float pixels = info.reach.x / (p.z * info.view.y) * 0.5 * info.view.w;
  float wide = pixels * info.reach.y;
  if (wide < 1.5) return;
  // A place right before the camera has a smaller reach.
  float reach = info.reach.x * min(1.0, info.reach.z / pixels);
  pixels = min(pixels, info.reach.z);
  vec3 right = slope(p, placeAt(at - ivec2(1, 0), 0), placeAt(at + ivec2(1, 0), 0));
  vec3 up = slope(p, placeAt(at + ivec2(0, 1), 0), placeAt(at - ivec2(0, 1), 0));
  vec3 n = normalize(cross(up, right)), v = -normalize(p);
  if (dot(n, v) < 0.0) n = -n;
  int turn = (at.x & 3) * 4 + (at.y & 3);
  // The 16 turns in an order that puts far ones beside each other.
  float angle = float((turn * 7) & 15) / 16.0, jitter = float((turn * 11 + 5) & 15) / 16.0;
  int steps = int(info.reach.w);
  float open = 0.0;
  for (int k = 0; k < 2; k++) {
    float a = (float(k) + angle) * PI * 0.5;
    vec2 way = vec2(cos(a), sin(a));
    vec3 line = vec3(way.x, -way.y, 0.0);
    // The normal in the plane of the line and of the view.
    vec3 across = normalize(cross(line, v)), tangent = cross(v, across);
    vec3 facing = n - across * dot(n, across);
    float share = length(facing);
    float lean = atan(dot(facing, tangent), dot(facing, v));
    vec2 most = vec2(cos(lean - PI * 0.5), cos(lean + PI * 0.5));
    // The highest thing to each side, as a cosine to the view.
    vec2 top = max(vec2(-1.0), most);
    for (int i = 0; i < steps; i++) {
      float t = (float(i) + 0.3 + 0.7 * jitter) / float(steps);
      float away = max(1.0 + float(i), t * t * pixels);
      vec2 to = way * away;
      // The lines of two pixels beside each other go far apart. A step has a
      // level whose texels are an eighth of its way at most, thus the reads of
      // neighbours lie close together in the memory.
      int level = clamp(findMSB(int(away)) - 3, 0, int(info.unit.y));
      for (int side = 0; side < 2; side++) {
        vec3 d = placeAt(at + ivec2(round(side == 0 ? -to : to)), level) - p;
        float far = length(d);
        float weight = clamp(3.0 - 3.0 * far / reach, 0.0, 1.0);
        float c = dot(d, v) / max(far, 0.0001) - 0.04;
        top[side] = max(top[side], mix(most[side], c, weight));
      }
    }
    // The light from the open part between the two, weighted by its angle to
    // the normal.
    float h0 = -acos(clamp(top.x, -1.0, 1.0)), h1 = acos(clamp(top.y, -1.0, 1.0));
    h0 = lean + max(h0 - lean, -PI * 0.5);
    h1 = lean + min(h1 - lean, PI * 0.5);
    float sum = 2.0 * cos(lean) + 2.0 * (h0 + h1) * sin(lean) - cos(2.0 * h0 - lean) - cos(2.0 * h1 - lean);
    open += share * 0.25 * sum;
  }
  color.x = clamp(mix(1.0, open * 0.5, smoothstep(1.5, 4.0, wide)), 0.0, 1.0);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
