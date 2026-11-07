// The depth range the light grid slices: from near the far plane's tenth, or
// three past the near plane, out to the lights' own nearest and farthest.
void shaderMain() {
  float near = Camera.sCameraNear, far = Camera.sCameraFar;
  float first = min(far - (far - near) * 0.1, near + 3.0);
  float last = far;
  uint lights = LightEnv.sLightEnvCount;
  for (uint i = 0u; i < lights; i++) {
    vec3 at = uintBitsToFloat(LightEnvDataHigh.sLightEnvPositionData[int(i)].xyz);
    float z = fma(at.z, Camera.sViewMatrix[2].z, fma(at.x, Camera.sViewMatrix[0].z, Camera.sViewMatrix[1].z * at.y)) + Camera.sViewMatrix[3].z;
    z = min(max(-z, near), far);
    first = min(first, z);
    last = max(last, z);
  }
  float logFirst = log2(first);
  float slices = 16.0 / (log2(last) - logFirst);
  imageStore(u0, 0, vec4(slices, slices * (log2(far) - logFirst), first / far, last / far));
}
