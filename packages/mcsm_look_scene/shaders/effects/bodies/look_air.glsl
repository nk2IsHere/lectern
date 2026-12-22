// The air of a build-time mod's look between the camera and a blended surface
// or a particle. The look sums its light and what it hides into a grid that
// ends each slice k of n at the depth 0.5 * (2 * end) ^ (k / n)
// (LookInputs.air). The including stage declares the grid with its sampler,
// the camera and the look's values.

// The light that the air before the pixel scatters towards the camera and in
// a the share of the pixel that shows.
vec4 airBefore(vec4 at) {
  float near = Camera.sCameraNear, far = Camera.sCameraFar;
  float z = far * near / (at.z * (far - near) + near);
  float n = float(textureSize(sampler3D(Sampler_sLookAir, Sampler_sLookAir_S), 0).z);
  float end = min(Scene.lookAirEnd, far), slices = log(end * 2.0) / n;
  float t = log(max(min(z, end), 0.0001) * 2.0) / (slices * n);
  vec3 place = vec3(at.xy * Camera.sBackbufferParams.xy, clamp(t - 0.5 / n, 0.5 / n, 1.0 - 0.5 / n));
  vec4 air = textureLod(sampler3D(Sampler_sLookAir, Sampler_sLookAir_S), place, 0.0);
  float share = clamp(z / (0.5 * exp(slices)), 0.0, 1.0);
  share *= mix(1.0, Scene.lookAirSky, smoothstep(end * 2.0, end * 4.0, z));
  vec3 light = air.rgb * share;
  light = mix(light, dot(light, vec3(0.3, 0.59, 0.11)) * Scene.sColorPlaneColor.rgb, Scene.sColorPlaneColor.w);
  return vec4(light * Camera.sExposure, mix(1.0, air.a, share));
}

// [colour] seen through the air. A surface that adds its light to the scene
// behind it leaves the light of the air to that scene.
vec3 throughAir(vec3 colour, float adds) {
  vec4 air = airBefore(gl_FragCoord);
  return colour * air.a + (adds > 0.5 ? vec3(0.0) : air.rgb);
}
