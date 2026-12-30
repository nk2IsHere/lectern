// The clear way from the camera to a place that it has to show, such as the
// player of a fight. The cut-out sets that give way to it (mode.z is 2) lose their
// texels nearer than the place, around the line to it and around the line through the
// middle of the view. Each program that draws such a set for the camera asks here
// with the same values, thus the depth and the light have the same holes. The maps
// of the shadows do not ask, and the ground keeps the shade of the leaves.

// Whether the pixel of a set that gives way is left out. [toEye] goes from its
// place to the camera and [eye] is the way that the camera looks. [to] is the way
// from the camera to the place that it has to show and in w the radius there, 0
// for none. The hole begins at the camera as a point. Its rim is a soft pattern. The
// program that draws the depth ahead of the others takes a little [more]. Without
// it a pixel at the rim could have the depth of a leaf and the colour of nothing.
bool clearsWay(highp vec3 toEye, highp vec3 eye, highp vec4 to, float more) {
  if (to.w <= 0.0) return false;
  highp float far = dot(to.xyz, eye), depth = -dot(toEye, eye);
  float share = clamp((far - 0.3 - depth) / 0.4, 0.0, 1.0);
  if (share <= 0.0 || depth <= 0.0) return false;
  // Where the pixel lies on the plane of the place, and how far that is from the
  // part between the place and the middle of the view.
  highp vec3 at = -toEye * (far / depth) - to.xyz, middle = eye * far - to.xyz;
  float along = clamp(dot(at, middle) / max(dot(middle, middle), 0.000001), 0.0, 1.0);
  share *= clamp(4.0 - 4.0 * length(at - middle * along) / to.w, 0.0, 1.0);
  return fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) < share + more;
}
