/// A program's raw sampler records (`u32[3]` each: the texture parameter
/// less the first texture's id, a value and a mask, where 0x100 is the
/// filter, set linear or clear point; formats/s2/shaders.md "Draw states"),
/// by its effect and features at quality 0, the only quality a slice takes
/// (higher ones move the shadow lookups' records). Mesh's follow the
/// material and go unread: its samplers come from its textures.
/// [LOCAL all 38,381 programs outside Mesh at quality 0 in the five packs;
/// the slicer checks every program it writes against this]
List<List<int>> s2ProgramSamplers(String effect, List<String> features) =>
    switch (effect) {
      // The particle property maps: position and orientation filtered,
      // and the 3D rotation map when the vertex stage reads one (a facing
      // particle turns to the camera and reads none).
      'Particle' || 'ParticleForceLinearDepth'
          when features.contains('PARTICLE_VERTEX_TEXTURE') =>
        features.contains('PARTICLE_ROTATION_3D_TEXTURE') &&
                !features.contains('PARTICLE_FACING') &&
                !features.contains('PARTICLE_FACING_3D')
            ? const [_linear75, _linear76, _linear78]
            : const [_linear75, _linear76],
      'FX_PostColor' when features.contains('POST_NEW_DEPTH_OF_FIELD') =>
        const [
          [26, 256, 256],
          [29, 256, 256],
          [31, 256, 256],
        ],
      'FX_DepthOfFieldBlurH1x' ||
      'FX_DepthOfFieldBlurHNear1x' ||
      'FX_DepthOfFieldBlurHFar1x' => const [
        [27, 256, 256],
      ],
      'FX_DepthOfFieldBlurV1x' => const [
        [28, 256, 256],
        [30, 256, 256],
      ],
      'FX_DepthOfFieldBlurVNear1x' => const [
        [28, 256, 256],
      ],
      'FX_DepthOfFieldBlurVFar1x' => const [
        [30, 256, 256],
      ],
      'FX_NewDepthOfFieldPrepareAndMerge' => const [
        [16, 0, 256],
      ],
      'MakeMipLevel' => const [
        [67, 256, 256],
      ],
      'FX_BlurUp' || 'CS_BokehSprites' => const [
        [67, 256, 256],
        [68, 256, 256],
      ],
      'FX_BokehRaster' => const [
        [26, 256, 256],
        [26, 256, 256],
        [7, 256, 256],
      ],
      'FX_CreateOutlineSrc' ||
      'DirectionalLightShadow' ||
      'DirectionalLightShadow_High' ||
      'ProjectedTextureShadow' => const [
        [18, 0, 256],
      ],
      'FX_CreateOutline' => const [
        [19, 0, 256],
      ],
      'FX_BrushOutline' || 'FX_BrushOutline_Simple'
          when features.contains('BRUSH_OUTLINE') ||
              features.contains('BRUSH_DEPTH_OF_FIELD') =>
        const [
          [19, 0, 256],
          [67, 0, 256],
        ],
      'FX_BrushOffsetApply' => const [
        [67, 0, 256],
        [68, 256, 256],
      ],
      _ => const [],
    };

const _linear75 = [75, 256, 256],
    _linear76 = [76, 256, 256],
    _linear78 = [78, 256, 256];
