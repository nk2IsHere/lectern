#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex depth/glass.vert
// The light that a pane of glass lets through, for the pane that is nearest
// to the key light, and its depth in w. The texels colour the light by their
// own colour and by how solid they are.
precision highp float;

layout(location = 0) in vec2 glassUv;
layout(location = 1) flat in vec4 glassColour;
layout(location = 2) flat in vec3 glassValues;
layout(location = 3) noperspective in float glassDepth;
layout(location = 0) out vec4 target;

uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0

const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

void main() {
  vec4 colour = glassColour, mean = glassColour;
  if (glassValues.y > 0.5) {
    // The middle of a texel. A smooth read would blur the frame.
    vec2 size = vec2(textureSize(Sampler_sMaterialInput0, 0));
    vec2 at = glassUv * size;
    float level = log2(max(max(length(dFdx(at)), length(dFdy(at))), 1.0));
    vec4 texel = textureLod(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), (floor(at) + 0.5) / size, level);
    vec4 all = textureLod(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), vec2(0.5), 16.0);
    if (glassValues.z < 0.5) texel.w = all.w = 1.0;
    colour *= texel;
    mean *= all;
  }
  // An empty texel is a hole.
  if (colour.w < 0.02) discard;
  vec3 hue = colour.rgb / max(max(colour.r, max(colour.g, colour.b)), 0.001);
  // The frame of a pane and its gleams are more solid than the glass around
  // them, or brighter in a texture of one alpha. They stop the light. The
  // panes of a window differ little, which more contrast makes visible.
  float grain = dot(colour.rgb, LUMINANCE) / max(dot(mean.rgb, LUMINANCE), 0.001);
  float solid = max(smoothstep(0.1, 0.3, colour.w - mean.w), step(0.97, colour.w));
  solid = max(solid, 0.8 * smoothstep(0.12, 0.4, grain - 1.0));
  vec3 through = mix(vec3(1.0), hue * clamp(grain * grain * 0.85, 0.4, 1.0), min(colour.w * 1.5, 1.0)) * (1.0 - solid);
  target = vec4(mix(vec3(1.0), through, glassValues.x), clamp(glassDepth, 0.0, 1.0));
}
