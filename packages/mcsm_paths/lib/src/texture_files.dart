// The pictures of textures in overlays. A converted texture is its KTX2 file
// alone (the KTX2-only design in docs/superpowers/specs). A mod's own art,
// such as S1's episode art in mods/ui, is a PNG.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'game_file.dart';
import 'mod_textures.dart';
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
/// The textures that the player's texture packs and the textures of other
/// episodes replace in [slice] by their name without the extension, each with
/// the form of its file ([ModTextures.forms]).
Map<String, ({int width, int height, int vkFormat, int levels})>
replacedTextures(String slice) {
  final out = <String, ({int width, int height, int vkFormat, int levels})>{};
  for (final pack in SliceOverlays.of(slice).packs) {
    final f = File('$pack/${ModTextures.forms}');
    if (!f.existsSync()) continue;
    final forms = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    for (final MapEntry(key: stem, :value) in forms.entries) {
      final [width, height, vkFormat, levels] = (value! as List).cast<int>();
      out[stem] ??= (
        width: width,
        height: height,
        vkFormat: vkFormat,
        levels: levels,
      );
    }
  }
  for (final (stem, file) in SliceOverlays.of(slice).lentTextures) {
    if (out.containsKey(stem)) continue;
    // The KTX2 header: vkFormat at 12, the width at 20, the height at 24 and
    // the count of the levels at 40.
    final head = ByteData.sublistView(file.range(0, 44));
    out[stem] = (
      width: head.getUint32(20, Endian.little),
      height: head.getUint32(24, Endian.little),
      vkFormat: head.getUint32(12, Endian.little),
      levels: head.getUint32(40, Endian.little),
    );
  }
  return out;
}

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
