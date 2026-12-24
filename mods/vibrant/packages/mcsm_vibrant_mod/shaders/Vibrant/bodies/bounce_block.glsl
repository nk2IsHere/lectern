// The lights and the cells of the bounce light, which vibrant_bounce.dart
// writes.
uniform Bounce {
  // The radiance of the sky above, at the horizon and of the ground outside of
  // the cells. zenith.w is the count of the lamps
  vec4 zenith;
  vec4 horizon;
  vec4 ground;
  // x the factor of the sun, y of the lamps of the frame, z of the lamps that
  // the lightmaps of the scene hold, w of the light that blocks emit
  vec4 strength;
  // x the words before the marks, y those before the sides, z the count of the
  // sides, w the texels of a row in the textures of the sides
  uvec4 cells;
  // x the first side of this update, y the sides of it, z the rays of each and w
  // the weight of the new light
  vec4 update;
  // x the number of the update for its rays, y the sides that have been written.
  // The texels of the others hold what the memory held before
  vec4 turn;
  // Four per lamp as LookLight.sources has them
  vec4 lamps[512];
} cb0;
