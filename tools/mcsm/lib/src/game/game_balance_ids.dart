// The identities that a balance plans with. A file is known by its size and
// CRC-32, as the content ids and the base records of the game folder know it
// (game_base.dart). An archive's entry gives both from the archive's index
// and is not read. A file on disk is read once for its CRC.

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_archive/prismarine_archive.dart';

import 'game_base.dart' show crcOf;
import 'game_files.dart' show hashGameFile, hashGameFiles;

/// The mark of an identity whose files were hashed whole.
const comparedMark = ':c';

/// The identity of each of [files] for a balance's plan, in their order,
/// `<size>:<crc>`. Files of the same size and CRC whose packed forms
/// differ, or of which one is a file on disk, are hashed on several
/// isolates and get the identity `<size>:<crc>:c<SHA-256>` ([comparedId]).
/// The second value is the count of files hashed.
Future<(List<String>, int)> fileIdentities(List<GameFile> files) async {
  final sums = [for (final f in files) '${f.length}:${crcOf(f)}'];
  final groups = <String, List<int>>{};
  for (var i = 0; i < files.length; i++) {
    (groups[sums[i]] ??= []).add(i);
  }
  final compare = [
    for (final g in groups.values)
      if (g.length > 1 && _formsDiffer([for (final i in g) files[i]])) g,
  ];
  if (compare.isEmpty) return (sums, 0);
  final hashed = [for (final g in compare) ...g];
  final hashes = await hashGameFiles([for (final i in hashed) files[i]]);
  final out = [...sums];
  for (var k = 0; k < hashed.length; k++) {
    out[hashed[k]] = '${sums[hashed[k]]}$comparedMark${hashes[k]}';
  }
  return (out, hashed.length);
}

/// The identity of [f] as [fileIdentities] gives it to a file that was
/// hashed, its size, CRC and SHA-256.
String comparedId(GameFile f) =>
    '${f.length}:${crcOf(f)}$comparedMark${hashGameFile(f)}';

/// Whether [files] of one size and CRC are not all entries packed the same
/// way, with the same method and packed size.
bool _formsDiffer(List<GameFile> files) {
  String? first;
  for (final f in files) {
    if (!f.packed) return true;
    final e = Archive.ofHandle(f.path, f.handle).entry(f.entry);
    final form = '${e.method}/${e.packed}';
    if ((first ??= form) != form) return true;
  }
  return false;
}

/// The spelling of the path [rel] that the file [f] has in its overlay, an
/// entry's name in its archive.
String spellingOf(GameFile f, String rel) {
  if (f.packed) return Archive.ofHandle(f.path, f.handle).name(f.entry);
  final d = f.diskPath;
  return d.substring(d.length - rel.length);
}

/// Opens each archive that a packed file of [files] is an entry of, for a
/// balance that reads them after their overlays are written again. Each
/// returned archive needs its close.
List<Archive> holdArchives(Iterable<GameFile> files) {
  final handles = <String, int>{};
  for (final f in files) {
    if (f.packed) handles[f.path] = f.handle;
  }
  final held = <Archive>[];
  try {
    for (final MapEntry(key: path, value: handle) in handles.entries) {
      final a = Archive.open(path);
      held.add(a);
      if (a.handle != handle) {
        throw StateError(
          'balance: $path changed while it was read; run the update again',
        );
      }
    }
  } on Object {
    for (final a in held) {
      a.close();
    }
    rethrow;
  }
  return held;
}
