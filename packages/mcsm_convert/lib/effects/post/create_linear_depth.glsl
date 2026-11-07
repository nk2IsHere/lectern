// Device depth to linear depth, by the camera's two projection terms.
void shaderMain() {
  float depth = SAMPLE(Sampler_sDepthBufferMap, IN_TEXCOORD0.xy).x;
  OUT(o0, vec4(Camera.sUnprojectDepthParam.y / (depth - Camera.sUnprojectDepthParam.x)));
}
