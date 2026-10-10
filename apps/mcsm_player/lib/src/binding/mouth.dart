/// Mouth.lua (research/2026-10-10/sp3/REPORT-mouth-mixing.md §5): the 15
/// shapes it knows. A rig's other mouth meshes (e.g. Olivia's Sad) never show.
const mouthShapes = {
  'AA', 'Default', 'EE', 'FV', 'Happy', 'HappyB', 'HappyC', 'I', 'LL', 'MM', //
  'None', 'O', 'Scared', 'SH', 'U',
};

/// `OnSetMouthShape`: empty or unknown → Default; a known shape without a
/// mesh → Happy for HappyB/C, else Default (one step, no re-check).
String mouthMesh(String? value, Set<String> meshes) {
  if (value == null || value.isEmpty || !mouthShapes.contains(value)) {
    return 'Default';
  }
  if (!meshes.contains(value)) {
    return value == 'HappyB' || value == 'HappyC' ? 'Happy' : 'Default';
  }
  return value;
}

/// Each of the agent's shape meshes → visible, for mouth shape [value]; null
/// when the rig has no AA mesh (Mouth.lua then registers no callback).
Map<String, bool>? mouthVisibility(Object? value, Set<String> meshes) {
  final keyed = meshes.intersection(mouthShapes);
  if (!keyed.contains('AA')) return null;
  final pick = mouthMesh(value is String ? value : null, keyed);
  return {for (final s in keyed) s: s == pick};
}
