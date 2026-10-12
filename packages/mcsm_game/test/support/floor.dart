/// A 2×1 floor of two tris (y = 0) and a separate degenerate tri.
Map<String, Object?> floor() {
  Map<String, Object?> tri(List<int> v, List<int> dest) => {
    'mFlags': 0,
    'mNormal': 0,
    'mVerts': v,
    'mEdgeInfo': [
      for (var j = 0; j < 3; j++) {'mEdgeDest': dest[j]},
    ],
    'mVertOffsets': [0, 0, 0],
    'mVertScales': [1, 1, 1],
  };
  return {
    'mName': 't.wbox',
    'mVerts': [
      for (final p in [
        [0, 0, 0],
        [2, 0, 0],
        [2, 0, 1],
        [0, 0, 1],
        [5, 0, 5],
        [6, 0, 5],
        [7, 0, 5],
      ])
        {'mFlags': 0, 'mPos': p},
    ],
    'mNormals': [
      [0, 1, 0],
    ],
    // Wound so the in-tri test (n·(e × w) ≥ −eps) holds inside.
    'mTris': [
      tri([0, 3, 2], [-1, -1, 1]),
      tri([0, 2, 1], [0, -1, -1]),
      tri([4, 5, 6], [-1, -1, -1]),
    ],
    'mQuads': [],
  };
}
