import 'package:mcsm_paths/mcsm_paths.dart' show sliceFileByCase;

/// [stem] as the mesh file of [slice] spells it, or [stem] itself when the
/// slice has no `meshes/<stem>.glb` in any case. Telltale's resource names
/// ignore case. S1's alternate QTE keys set the mesh
/// `ui_action_promptKeyboardq.d3dmesh` for the file
/// `ui_action_promptKeyboardQ` [SRC S1 QuickTimeEvent_UI.lua
/// overrideButtonMeshes]. The cooked meshes keep the file's spelling.
// alloc-cold: a mesh stem's first ask per slice.
String slicedMeshStem(String slice, String stem) {
  final known = _sliced[slice] ??= {}; // alloc: a slice's first mesh
  return known[stem] ??= _byCase(slice, stem);
}

final _sliced = <String, Map<String, String>>{};

// alloc-cold: once per slice and stem.
String _byCase(String slice, String stem) {
  final path = sliceFileByCase(slice, 'meshes/$stem.glb');
  if (path == null) return stem;
  final name = path.substring(path.lastIndexOf('/') + 1);
  return name.substring(0, name.length - '.glb'.length);
}
