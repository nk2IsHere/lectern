// The block of the auto exposure.
uniform Exposure {
  // x the lowest log2 luminance of the histogram, y one over its range,
  // z the time step in seconds, w 1 to take the measured value at once
  vec4 params;
  // x and y the limits of the adapted log2 luminance, z the speed towards a
  // brighter scene, w the speed towards a darker one
  vec4 adapt;
  // x and y the size of the image, z the pixels between two samples, w 1 for
  // an image of display values
  vec4 image;
  // x the stops of the camera's exposure that the image holds
  vec4 camera;
} cb0;
