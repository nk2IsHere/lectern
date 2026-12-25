// The block of the particles in the air. The kinds are embers, dust and rain in
// this order.
uniform Weather {
  // xyz the camera's position, w its near plane
  vec4 camera;
  // xyz the right axis over the tangent of half the angle of view, w the far
  // plane
  vec4 right;
  // xyz the up axis over the tangent of half the angle of view, w the factor
  // of the camera's exposure
  vec4 up;
  // xyz the view direction, w 1 for a depth that is 0 at the near plane
  vec4 forward;
  // x the metres that a pixel of the target covers at a view depth of 1, y the
  // pixels of the depth for one of the target, z the factor of the light, w 1
  // to write display values
  vec4 target;
  // x to z the side of each kind's box around the camera in metres, w the time
  // in seconds, which starts again after 64
  vec4 sides;
  // xyz the direction in which the rain falls, w its length in metres
  vec4 fall;
  // xyz the way that a kind has gone in sides of its box, which starts again
  // after 8, w the count of its particles
  vec4 drift[3];
  // rgb the light of a kind, w the mean side of a particle in metres
  vec4 colour[3];
  // rgb the colour of the scene's own fog, w its density in powers of 2 per
  // metre
  vec4 fog;
  // x the distance at which that fog starts, y its greatest opacity, z the
  // share of the light of the air before a particle that shows, 0 where the
  // target has that light already
  vec4 fogRange;
} weather;
