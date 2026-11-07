// A mip level of a texture array's first layer.
void shaderMain() {
  OUT(o0, texture(sampler2DArray(Sampler_sPostInput0, Sampler_sPostInput0_S), vec3(IN_TEXCOORD0.xy, 0.0)));
}
