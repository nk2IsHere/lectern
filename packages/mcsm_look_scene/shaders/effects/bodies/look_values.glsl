// The values of a build-time mod's light, which the builder writes into the
// rows of BufferScene that only the exe's line drawing and its old fog read
// (mcsm_look's surface_look.dart, whose order a test keeps equal). The block
// keeps the exe's layout.
uniform BufferScene {
  vec4 sColorPlaneColor;
  // rgb the factors of the ambient light, w the factor of a material's own
  // emissive light
  vec4 lookAmbient;
  vec3 sShadowColor;
  // The shadows on characters as four numbers of 8 bits: the share of the
  // light that a shadow of their own takes, its levels in the low 4 bits and
  // the share of the glowing blocks without local lights in 15ths above
  // them, the power of the ambient occlusion in 63rds and the factor of the
  // ambient light without local lights in 63rds
  uint lookSkin;
  // The strength of the screen's reflections (bodies/look_mirror.glsl)
  float lookMirror;
  // The factors of the key light's red, green and blue and of the lights of a
  // character's rig as four numbers of 8 bits, the last in 63rds
  uint lookSun;
  float sShadowLightBleedReduction;
  float sShadowCinLightBleedReduction;
  vec2 sShadowMomentDepthBias;
  vec2 sShadowCinMomentDepthBias;
  vec4 sTetrahedralMatrices[12];
  float sShadowAtlasResolution;
  float sShadowAtlasInvResolution;
  // The web of light under water as four numbers of 8 bits, the strength,
  // the cells per unit of length, the speed and the share on every block of
  // a scene that lies under water, then the factors of the water's colour
  // and the power of the ambient occlusion in 63rds, 1 for the shipped one
  uint lookCaustics;
  uint lookWater;
  float sHDRRange;
  float sGlobalLevelScalar;
  float sGlobalLevelAdder;
  float sGlobalLevelIntensity;
  // x the factor of the key light, y of the local lights, z the contrast of
  // a smooth shadow's edge, w the cells of a blocky shadow per unit of
  // length, 0 for a smooth one
  vec4 lookLight;
  // The sky above, at the horizon and the ground below as factors of the
  // ambient light at the surface. w holds the factors of the sky's
  // reflection, of the lights' highlights and of the light through leaves.
  vec4 lookZenith;
  vec4 lookHorizon;
  vec4 lookGround;
  // x the reflectance of a surface that is no metal, y the brightness from
  // which a highlight blooms, z the strength of the skyline and the clouds in
  // a reflection, w the strength of the blocks' relief
  vec4 lookSurface;
  float sMaterialSceneTime;
  // The view depth at which the grid of the look's air ends, 0 without one,
  // and the share of the air before the sky
  float lookAirEnd;
  float lookAirSky;
  // The factor of the depth at which the water hides its ground
  float lookWaterDepth;
} Scene;
