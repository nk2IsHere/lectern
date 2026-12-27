import 'dart:typed_data';

import '../materials/library_form.dart';
import '../materials/look_material.dart';

// The sway of the leaves of the corrections of the original games. The vertex
// function of S2's plants pushes each face along its own normal, by up to 0.04
// metres for each unit of its strength. The faces of a leaf block thus part at
// the corners, by two or three texels at the strength of most trees.

/// The start of the names of the textures of leaf blocks.
const _leafTextures = 'tile_leaves';

/// The members with the strengths near the camera and far from it, across and
/// upwards, whose names the game's data leaves out.
const _strengths = ['p633554e9', 'pf83f080b'];

/// The strength whose push is half a texel of a block.
const leafSway = 0.8;

// alloc-cold: once per material's values made.
/// Lowers the sway of a block of leaves in [block], the rows of the entry
/// [layout] of the material [m], to where its faces stay together. The rows of
/// other materials stay.
void calmLeaves(LookMaterial m, LibraryLayout layout, Uint8List block) {
  if (m.base?.stem.startsWith(_leafTextures) != true) return;
  final values = block.buffer.asFloat32List(
    block.offsetInBytes,
    block.lengthInBytes >> 2,
  );
  for (final member in layout.members) {
    if (!_strengths.contains(member.name)) continue;
    for (var i = member.at; i < member.at + member.size; i++) {
      if (i < values.length && values[i] > leafSway) values[i] = leafSway;
    }
  }
}
