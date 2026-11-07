// The depth range the light grid slices: from near the far plane's tenth, or
// three past the near plane, out to the lights' own nearest and farthest.
void shaderMain() {
  float near = CAMERA(5).z, far = CAMERA(5).w;
  float first = min(far - (far - near) * 0.1, near + 3.0);
  float last = far;
  uint lights = BufferLightEnv_B.data[25].x;
  for (uint i = 0u; i < lights; i++) {
    vec3 at = uintBitsToFloat(BufferLightEnvData_High_B.data[int(i)].xyz);
    float z = fma(at.z, CAMERA(18).z, fma(at.x, CAMERA(16).z, CAMERA(17).z * at.y)) + CAMERA(19).z;
    z = min(max(-z, near), far);
    first = min(first, z);
    last = max(last, z);
  }
  float logFirst = log2(first);
  float slices = 16.0 / (log2(last) - logFirst);
  imageStore(u0, 0, vec4(slices, slices * (log2(far) - logFirst), first / far, last / far));
}
