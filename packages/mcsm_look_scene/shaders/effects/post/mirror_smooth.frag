#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The rays of post/mirror_trace.frag without holes and hard ends. A ray that
// got out of sight shows a guess, and one beside it that met a wall shows
// that wall. A cell belongs to the kind of most of its neighbours on the same
// surface. Near a border it also receives the mean ray of the other kind with
// its weight, up to a half, for a blend of both over several cells.
precision highp float;

uniform texture2D rays;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 ray;
// The length and the weight of the other kind's ray and the way on the screen
// to the cells that it comes from, which see what this cell may not
layout(location = 1) out vec4 other;

void main() {
  ivec2 here = ivec2(gl_FragCoord.xy), last = textureSize(rays, 0) - 1;
  ray = texelFetch(rays, here, 0);
  other = vec4(0.0);
  if (ray.y <= 0.0) return;
  // The sums of the lengths, the shares and the mips with their weights in w,
  // for the rays that met something and for the lost ones
  vec4 met = vec4(0.0), lost = vec4(0.0);
  vec2 toMet = vec2(0.0), toLost = vec2(0.0);
  for (int y = -3; y <= 3; y++) {
    for (int x = -3; x <= 3; x++) {
      vec4 r = texelFetch(rays, clamp(here + ivec2(x, y) * 2, ivec2(0), last), 0);
      // The depths of a flat surface at a flat angle differ much.
      if (r.y <= 0.0 || abs(r.z - ray.z) > 0.15 * abs(ray.z)) continue;
      float weight = exp(-0.12 * float(x * x + y * y));
      vec4 v = vec4(abs(r.x), r.y, r.w, 1.0) * weight;
      vec2 way = vec2(x, y) * weight;
      if (r.x < 0.0) {
        lost += v;
        toLost += way;
      } else {
        met += v;
        toMet += way;
      }
    }
  }
  float share = lost.w / (lost.w + met.w);
  bool away = share > 0.5;
  vec4 most = away ? lost : met, side = away ? met : lost;
  if (ray.x < 0.0 != away) ray = vec4(most.x / most.w, most.y / most.w, ray.z, most.z / most.w);
  ray.x = abs(ray.x);
  if (side.w > 0.0) {
    vec2 way = (away ? toMet : toLost) / side.w * 2.0 / vec2(last + 1);
    other = vec4(side.x / side.w, min(share, 1.0 - share), way);
  }
}
