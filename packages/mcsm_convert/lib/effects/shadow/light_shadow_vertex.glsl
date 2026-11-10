// The old screen-space light passes' vertex stage: the quad as given, its
// viewport position, and the ray through it into the light's space at the
// far plane, which the pixel stage scales by linear depth.
void shaderMain() {
  OUT(V_TEXCOORD0, vec4(fma(IN_TEXCOORD0.xy, Camera.sViewport.xy, Camera.sViewport.zw), 0.0, 0.0));
  float halfHeight = Camera.sTanCameraVFOV * Camera.sCameraFar * 0.5;
  float halfWidth = halfHeight * Camera.sCameraAspectRatio;
  vec4 ray = fma(Shadow.sShadowMatrix0[0], vec4(halfWidth * IN_POSITION0.x), vec4(halfHeight * IN_POSITION0.y) * Shadow.sShadowMatrix0[1]);
  OUT(V_TEXCOORD1, fma(Shadow.sShadowMatrix0[2], vec4(-Camera.sCameraFar), ray));
  OUT(V_POSITION, IN_POSITION0);
}
