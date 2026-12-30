/// The parts of a frame that a look reads, by their role.
enum FrameInput {
  /// The scene's colour as the main pass leaves it.
  sceneColour,

  /// The scene's depth, 1 at the near plane and 0 at the far one. In a frame
  /// with a display output it is 0 at the near plane.
  depth,

  /// The distance along the view of the opaque surfaces.
  linearDepth,

  /// The strength of the glow of each pixel's surface in x, 0 without glow.
  glowMask,

  /// The glow of the blended surfaces over [glowMask], where the builder
  /// draws them apart from it.
  glowOver,

  /// One texel of the format R32_FLOAT that a look writes its exposure into
  /// and that holds the last frame's until then after a cut.
  exposure,

  /// The moment shadow maps of the key light and of the local lights, an
  /// array with 5 mips.
  shadowMaps,

  /// The key light's cascades, a texel buffer with a row of the view depths
  /// at which each cascade ends as shares of the far plane, then 13 rows per
  /// cascade. The rows 4 to 6 after 13 times the cascade give the place in
  /// its shadow map and the depth of a point.
  shadowCascades,

  /// The light of the key light that glass lets through, a texture with a
  /// square per cascade from left to right. It has the glass nearest to the
  /// light, whose depth is in w. A point behind that depth takes the colour
  /// as a factor of the key light. Only a frame with such glass has it. In a
  /// scene that the look lights anew it is one square beside [sunNear].
  glassShadow,

  /// The bits of the local lights of [LookLight.list] that reach each tile
  /// of 32 pixels and each of 16 slices, a 3D texture of 128 bits.
  lightGrid,

  /// The factor and the offset that turn the log2 of a view depth as a share
  /// of the far plane into a slice of [lightGrid], a texel buffer.
  lightGridSlices,

  /// The depth of what the sun meets first in a map around the camera and in
  /// one over the set, for a scene that the look lights anew
  /// ([LookLight.sunMaps]). The near one is an array with a layer for what
  /// stands still and one for what moves.
  sunNear,
  sunFar,

  /// The depth around each glowing block with a shadow in such a scene, six
  /// layers a block ([LookLight.lamps]).
  lampShadows,
}
