#version 460 core
// vertex depth/gbuffer.vert
// The pixel stage of SceneGBuffer of Minecraft2.exe for a material whose
// G-buffer programs read none of its values and discard nothing. With
// OUTPUT_DEPTH a second target takes the linear depth.
precision highp float;

// static OUTPUT_DEPTH

layout(location = 0) in vec4 normalMotion;
layout(location = 0) out vec4 gbuffer;
#if OUTPUT_DEPTH
layout(location = 1) in vec4 linearDepth;
layout(location = 1) out vec4 depth;
#endif

void main() {
  gbuffer = normalMotion;
#if OUTPUT_DEPTH
  depth = vec4(linearDepth.w);
#endif
}
