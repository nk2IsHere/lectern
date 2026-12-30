// The camera of the views of the probes and of the voxel copy.
uniform View {
  // xyz the camera and w the far plane, 0 for spheres over the whole scene
  vec4 camera;
  // The axes of the view, x and y scaled to the edges of the frame. right.w
  // is 1 for a scene of display values
  vec4 right;
  vec4 up;
  vec4 forward;
} cb0;

vec3 shown(vec3 linear) {
  return cb0.right.w > 0.5 ? pow(max(linear, vec3(0.0)), vec3(1.0 / 2.2)) : linear;
}
