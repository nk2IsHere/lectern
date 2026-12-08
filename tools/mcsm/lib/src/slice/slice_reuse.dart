// The textures that a slice takes from the overlays that the same commit
// made before it. A texture's files depend on its source file alone. A slice
// made by `mcsm game update` lists the source hash and the files of each of
// its textures beside it, `<slice>.textures.json` in the staging folder. A
// later slice of the same commit takes the files of a texture with the same
// source and stem from that overlay of the game folder, once each file there
// has the listed size and CRC. An episode's female overlay takes nearly all
// of its textures from its episode this way.

import 'dart:convert';
import 'dart:io';

/// One converted file of a texture with its path in the slice, its CRC-32
/// and its size.
typedef TextureFile = (String rel, int crc, int size);

/// Returns the key of a texture in a [reuseTable] from its source's SHA-1
/// and its stem.
String reuseKey(String sha, String stem) => '$sha|${stem.toLowerCase()}';

/// The path of the texture list of the slice [name] in [slices].
String textureListPath(String slices, String name) =>
    '$slices/$name.textures.json';

/// Returns the textures that [commit] made in the [overlays] of a game
/// folder, each with the overlay that holds its files, from the texture
/// lists in [slices]. An overlay that the folder lacks or that has no list
/// of [commit] gives nothing.
Map<String, (String, List<TextureFile>)> reuseTable(
  String slices,
  List<String> overlays,
  String commit,
) {
  final out = <String, (String, List<TextureFile>)>{};
  for (final overlay in overlays) {
    final name = overlay.substring(overlay.lastIndexOf('/') + 1);
    final f = File(textureListPath(slices, name));
    if (!f.existsSync() || !Directory(overlay).existsSync()) continue;
    final Map<String, Object?> j;
    try {
      j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    } on FormatException {
      continue;
    }
    if (j['commit'] != commit) continue;
    for (final row in (j['textures'] as List? ?? const []).cast<List>()) {
      out.putIfAbsent(reuseKey(row[0] as String, row[1] as String), () {
        return (
          overlay,
          [
            for (final x in (row[2] as List).cast<List>())
              (x[0] as String, x[1] as int, x[2] as int),
          ],
        );
      });
    }
  }
  return out;
}

/// Writes the texture list of a slice at [path] with [commit] and each
/// texture's source hash, stem and files.
void writeTextureList(
  String path,
  String commit,
  List<(String, String, List<TextureFile>)> textures,
) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'commit': commit,
        'textures': [
          for (final (sha, stem, files) in textures)
            [
              sha,
              stem,
              [
                for (final (rel, crc, size) in files) [rel, crc, size],
              ],
            ],
        ],
      }),
    );
}
