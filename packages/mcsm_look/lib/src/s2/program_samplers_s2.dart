/// A post program's raw sampler records (`u32[3]` each; formats/s2/shaders.md
/// "Draw states"), by its effect and features: one set per effect, and for
/// FX_PostColor a second when depth of field asks for its lookups. Mesh's
/// follow the material and go unread: its samplers come from its textures.
/// [LOCAL the treasure room's 7,890 programs; the slicer checks every program
/// it writes against this]
List<List<int>> s2ProgramSamplers(String effect, List<String> features) =>
    switch (effect) {
      'FX_PostColor' when features.contains('POST_NEW_DEPTH_OF_FIELD') =>
        const [
          [26, 256, 256],
          [29, 256, 256],
          [31, 256, 256],
        ],
      'FX_DepthOfFieldBlurH1x' => const [
        [27, 256, 256],
      ],
      'FX_DepthOfFieldBlurV1x' => const [
        [28, 256, 256],
        [30, 256, 256],
      ],
      'FX_NewDepthOfFieldPrepareAndMerge' => const [
        [16, 0, 256],
      ],
      'MakeMipLevel' => const [
        [67, 256, 256],
      ],
      _ => const [],
    };
