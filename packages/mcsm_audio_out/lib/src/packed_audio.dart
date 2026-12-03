import 'package:mcsm_audio/mcsm_audio.dart' show sliceVoiceDir;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final _mapped = <String>{};

// alloc-cold: once per slice in an isolate.
/// Maps each stored entry under `audio/` of [slice]'s packed overlays to
/// the path it would have in its overlay's folder ([GameFile.diskPath]),
/// once per slice in an isolate. The native engine, the decoders and the
/// streams then read the entry's bytes in its archive for that path. A
/// folder overlay needs nothing. Each voice line that the slice's voice
/// folder ([sliceVoiceDir]) lacks, held by an overlay beneath it, is mapped
/// as `<voice folder>/<file>` too, as the native mixer and the cache read a
/// line there. Throws when a sound file is compressed in its archive.
void mapSliceAudio(String slice) {
  if (!_mapped.add(slice)) return;
  try {
    sliceFiles(slice, 'audio', recursive: true).forEach(_map);
    final dir = sliceVoiceDir(slice);
    for (final f in sliceFiles(slice, 'audio/voice')) {
      final at =
          '$dir/${f.diskPath.substring(f.diskPath.lastIndexOf('/') + 1)}';
      if (f.diskPath.toLowerCase() == at.toLowerCase()) continue;
      if (f.storedRange case final r?) {
        mapSoundRange(at, r.path, r.offset, r.length);
      }
    }
  } on StateError {
    _mapped.remove(slice);
    rethrow;
  }
}

final _mappedBanks = <String>{};

// alloc-cold: once per bank folder in an isolate.
/// Maps each stored entry under the bank folders [dirs] of packed overlays
/// to the path it would have in its overlay's folder, once per folder in
/// an isolate. [dirs] are such paths ([sliceDiskPath]) in any overlay. A
/// bank of a folder overlay needs nothing. Throws when a sound file is
/// compressed in its archive.
void mapBankAudio(Iterable<String> dirs) {
  for (final dir in dirs) {
    if (!_mappedBanks.add(dir)) continue;
    try {
      diskFiles(dir, recursive: true).forEach(_map);
    } on StateError {
      _mappedBanks.remove(dir);
      rethrow;
    }
  }
}

void _map(GameFile f) {
  if (!f.packed) return;
  final r = f.storedRange;
  if (r != null) {
    mapSoundRange(f.diskPath, r.path, r.offset, r.length);
  } else if (_sound.hasMatch(f.name)) {
    throw StateError(
      '${f.name} is compressed in ${f.path} and cannot be played in '
      'place. Pack the overlay again with mcsm game pack, which stores '
      'audio.',
    );
  }
}

final _sound = RegExp(r'\.(ogg|mp3|wav)$', caseSensitive: false);
