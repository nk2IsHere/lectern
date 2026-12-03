import 'package:mcsm_paths/mcsm_paths.dart';

/// The input that ffmpeg and ffprobe read for the sound at [path], a path
/// in an overlay's folder: the file itself, or for an entry of a packed
/// overlay's archive its bytes in the archive through ffmpeg's subfile
/// protocol. Null when neither is there. Throws when the entry is
/// compressed in its archive.
String? ffmpegInput(String path) {
  final f = diskGameFile(path);
  if (f == null) return null;
  if (!f.packed) return f.path;
  final r =
      f.storedRange ??
      (throw StateError(
        '$path is compressed in ${f.path}. Pack the overlay again with mcsm '
        'game pack, which stores audio.',
      ));
  return 'subfile,,start,${r.offset},end,${r.offset + r.length},,:${r.path}';
}
