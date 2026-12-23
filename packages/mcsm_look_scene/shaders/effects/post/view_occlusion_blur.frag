#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The mean of 4 by 4 pixels of post/view_occlusion.frag, whose 16 turns they
// hold, without those of another depth. In w is the share that is hidden.
precision highp float;

uniform texture2D source;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

float depthOf(vec4 c) { return dot(c.yz, vec2(255.0, 1.0)) / 255.0 * 16.0; }

void main() {
  ivec2 at = ivec2(gl_FragCoord.xy), last = textureSize(source, 0) - 1;
  color = texelFetch(source, at, 0);
  float here = depthOf(color), sum = 0.0, all = 0.0;
  // The slope of the depth, by which a flat side stays one side.
  float x0 = depthOf(texelFetch(source, max(at - ivec2(1, 0), ivec2(0)), 0)) - here;
  float x1 = depthOf(texelFetch(source, min(at + ivec2(1, 0), last), 0)) - here;
  float y0 = depthOf(texelFetch(source, max(at - ivec2(0, 1), ivec2(0)), 0)) - here;
  float y1 = depthOf(texelFetch(source, min(at + ivec2(0, 1), last), 0)) - here;
  vec2 slope = vec2(abs(x0) < abs(x1) ? -x0 : x1, abs(y0) < abs(y1) ? -y0 : y1);
  for (int y = -2; y < 2; y++) {
    for (int x = -2; x < 2; x++) {
      vec4 c = texelFetch(source, clamp(at + ivec2(x, y), ivec2(0), last), 0);
      float off = abs(depthOf(c) - here - dot(slope, vec2(x, y)));
      float weight = 1.0 - smoothstep(0.01, 0.03, off);
      sum += c.x * weight;
      all += weight;
    }
  }
  if (all > 0.0) color.x = sum / all;
  color.w = 1.0 - color.x;
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
