// The lights of the bounce light, which BounceLights writes (bounce.dart).
uniform Bounce {
  // The radiance of the sky above, at the horizon and of the ground outside
  // the voxel copy. zenith.w is the count of the lamps
  vec4 zenith;
  vec4 horizon;
  vec4 ground;
  // x the factor of the sun, y of the lamps of the frame, z of the lamps that
  // the shipped lightmaps hold
  vec4 strength;
  // Four per lamp as LookLight.lamps has them, the lamps of the lightmaps
  // first
  vec4 lamps[512];
} cb0;
