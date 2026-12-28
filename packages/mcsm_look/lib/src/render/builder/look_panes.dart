part of 'look_passes.dart';

// The panes of glass of the corrections of the original games. A window of S1
// has a thin box for each block, and the camera sees the rims of the boxes as
// bright lines through the glass. Such boxes draw without their rims here
// (mesh/mesh_thin_box.vert).

/// The indices of one box and the most metres of the thickness of a pane.
const _boxIndices = 36, _paneMost = 0.1;

/// The floats of MaterialParams with the direction of the thin side.
final _thinSideAt = _paramAt['detail_move']! * 4;

/// The thin sides of the meshes of panes by their bounds.
final _thinSides = Expando<int>('thin sides');

/// The axis of the thin side of the mesh of panes with the only set [prim], the
/// texture [diffuse] and the [bounds], or -1 for another mesh.
int _thinSide(TextureRef diffuse, _Prim prim, Map<String, MeshBounds> bounds) {
  if (prim.indices % _boxIndices != 0 ||
      diffuse is! FileTexture ||
      !diffuse.stem.startsWith('tile_glass') &&
          !diffuse.stem.startsWith('tile_windows')) {
    return -1;
  }
  return _thinSides[bounds] ??= _newThinSide(bounds);
}

// alloc-cold: once per mesh of glass.
int _newThinSide(Map<String, MeshBounds> bounds) {
  if (bounds.length != 1) return -1;
  final box = bounds.values.first;
  if (box.max.x - box.min.x <= _paneMost) return 0;
  if (box.max.y - box.min.y <= _paneMost) return 1;
  return box.max.z - box.min.z <= _paneMost ? 2 : -1;
}
