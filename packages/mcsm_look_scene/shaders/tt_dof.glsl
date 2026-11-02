// S1's depth of field, shared constants (mcsm_look DofParams.uniforms();
// formats/telltale/visual/post.md "Depth of field").

uniform DofInfo {
  // sDofNearBlurryPlaneZ, sDofNearSharpPlaneZ, sDofFarSharpPlaneZ,
  // sDofFarBlurryPlaneZ (camera-space z, negative in front).
  vec4 planes;
  // sDofNearScale, sDofFarScale, sDofMaxCocRadiusPixels,
  // sDofInvNearBlurRadiusPixels.
  vec4 scales;
  // sDepthOfFieldNearMax, sDepthOfFieldFarMax, sDofFarRadiusRescale,
  // sDofCoverageBoost.
  vec4 mixes;
  // sDofResolutionFraction, sDofFarResolutionFraction.
  vec4 steps;
}
dof;
