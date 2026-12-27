// The block of the fog. The froxel grid divides the view into columns and
// into slices of depth. Slice k of n starts at the depth
// near * (far / near) ^ (k / n).
uniform Fog {
  // xyz the camera's position, w its near plane
  vec4 camera;
  // xyz the right axis times the tangent of half the angle of view, w the
  // camera's far plane
  vec4 right;
  // xyz the up axis times the tangent of half the angle of view, w 0 for a frame
  // that lights each slice, 1 or 2 for one that lights every second slice
  vec4 up;
  // xyz the view direction, w 1 for a scene whose depth is 0 at the near plane
  vec4 forward;
  // The camera of the last frame. The axes are divided by their tangents.
  // w of the first the share of the last frame in a froxel, w of the others
  // the red, green and blue that the ambient light has gained since then with
  // the light of the scene's sky
  vec4 lastCamera;
  vec4 lastRight;
  vec4 lastUp;
  vec4 lastForward;
  // xyz the froxels along x, y and depth, w the frames since the
  // last cut
  vec4 grid;
  // x the near end, y the far end, z the log of far over near, w the time in
  // seconds
  vec4 depth;
  // x the scattering per metre, y its falloff per metre of height, z the
  // height of the full density, w the strength of the rays that waves make
  vec4 air;
  // rgb the key light, w its cascades
  vec4 sun;
  // xyz the direction towards the key light, w the light of the air from
  // which it glows, as a factor of the mean over all directions
  vec4 sunDirection;
  // rgb the ambient light
  vec4 ambient;
  // x the anisotropy, y the strength of the lamps, z their largest radius,
  // w the share of the fog before the sky
  vec4 scatter;
  // xyz the bias of the shadow maps, w the exposure of the scene
  vec4 bias;
  // xy the size of the scene in pixels, z the strength of the beams of large
  // spot lights, w the rays per metre
  vec4 image;
  // rgb the tint of the scene's frame, w its share
  vec4 tint;
  // x the shadow map layers of the cascades, 6 bits each
  uvec4 layers;
  // The local lights that light the air
  uvec4 mask;
  // The columns u, v and w of the four faces of a point light's shadow
  vec4 faces[12];
  // rgb a light from far above that only the air shows, xyz the direction
  // towards it. w of the first how far the lamps shine into the air, w of the
  // second the share of the air that drifts in clouds
  vec4 beam;
  vec4 beamDirection;
  // x the strength of the key light in a beam, whose surroundings are in shade,
  // 0 for air that shows all light alike, y the depth at which the air has half
  // of its density, z the share of the key light that air in the open has, w the
  // width of a beam's cells
  vec4 shape;
  // xyz one of the two level axes across the key light, w the share by which
  // the air hides what is behind it
  vec4 across;
  // x the density of the air behind the grid as a factor of the one in it
  vec4 distant;
} cb0;

// The density of a froxel that nobody sees (fog_reach.comp)
const float HIDDEN = -1000.0;

float fogDepth(float t) {
  return cb0.depth.x * exp(t * cb0.depth.z);
}

float fogSlice(float z) {
  return log(max(z, 1e-4) / cb0.depth.x) / cb0.depth.z;
}
