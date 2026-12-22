// The pictures of textures in overlays. A converted texture is its KTX2 file
// alone (the KTX2-only design in docs/superpowers/specs). A mod's own art,
// such as S1's episode art in mods/ui, is a PNG.

import 'dart:io';

import 'game_file.dart';
import 'list_slashed.dart';
import 'slice_files.dart';

/// The path of the converted texture [stem] in an overlay.
String texturePath(String stem) => 'textures/$stem.ktx2';

/// The path of a mod's own art [stem], a PNG beside the converted KTX2
/// textures, such as the UI mod's pad glyphs.
String modArtPath(String stem) => 'textures/$stem.png';

// alloc-cold: once per texture that a caller keeps.
/// The texture [stem] of the player's texture packs that apply to the overlay
/// folder [dir], or null.
GameFile? packTextureFile(String dir, String stem) {
  for (final pack in SliceOverlays.of(dir).packs) {
    if (overlayGameFile(pack, texturePath(stem)) case final f?) return f;
  }
  return null;
}

// alloc-cold: once per session.
/// The names of the textures that the player's texture packs replace in
/// [slice], without their extension.
Set<String> replacedTextures(String slice) => {
  for (final pack in SliceOverlays.of(slice).packs)
    for (final e in listSlashed(Directory('$pack/textures')))
      if (e is File && e.path.endsWith('.ktx2'))
        e.path.substring(e.path.lastIndexOf('/') + 1, e.path.length - 5),
};

/// The picture of the texture [stem] in the overlay folder [dir] itself: that
/// of a texture pack of the player's, else its converted KTX2 file, else the
/// PNG of a mod's own art. Null when it holds none.
GameFile? overlayTextureFile(String dir, String stem) =>
    packTextureFile(dir, stem) ??
    overlayGameFile(dir, texturePath(stem)) ??
    overlayGameFile(dir, modArtPath(stem));

/// The picture of the texture [stem] in the overlays that [slice] reads, as
/// [overlayTextureFile] finds it.
GameFile? sliceTextureFile(String slice, String stem) =>
    sliceGameFile(slice, texturePath(stem)) ??
    sliceGameFile(slice, modArtPath(stem));

/// Whether [f] is a converted texture's KTX2 file, not a mod's PNG.
bool isKtx2Texture(GameFile f) => f.baseName.toLowerCase().endsWith('.ktx2');
