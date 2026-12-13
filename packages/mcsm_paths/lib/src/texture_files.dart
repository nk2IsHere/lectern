// The pictures of textures in overlays. A converted texture is its KTX2 file
// alone (the KTX2-only design in docs/superpowers/specs). A mod's own art,
// such as S1's episode art in mods/ui, is a PNG.

import 'game_file.dart';
import 'slice_files.dart';

/// The path of the converted texture [stem] in an overlay.
String texturePath(String stem) => 'textures/$stem.ktx2';

/// The path of a mod's own art [stem], a PNG beside the converted KTX2
/// textures, such as the UI mod's pad glyphs.
String modArtPath(String stem) => 'textures/$stem.png';

/// The picture of the texture [stem] in the overlay folder [dir] itself: its
/// converted KTX2 file, else the PNG of a mod's own art. Null when it holds
/// neither.
GameFile? overlayTextureFile(String dir, String stem) =>
    overlayGameFile(dir, texturePath(stem)) ??
    overlayGameFile(dir, modArtPath(stem));

/// The picture of the texture [stem] in the overlays that [slice] reads, as
/// [overlayTextureFile] finds it.
GameFile? sliceTextureFile(String slice, String stem) =>
    sliceGameFile(slice, texturePath(stem)) ??
    sliceGameFile(slice, modArtPath(stem));

/// Whether [f] is a converted texture's KTX2 file, not a mod's PNG.
bool isKtx2Texture(GameFile f) => f.baseName.toLowerCase().endsWith('.ktx2');
