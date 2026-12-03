import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';

final _mapped = <String>{};

// alloc-cold: once per slice in an isolate.
/// Maps each stored entry under `audio/` of [slice]'s packed overlays to
/// the path it would have in its overlay's folder ([GameFile.diskPath]),
/// once per slice in an isolate. The native engine, the decoders and the
/// streams then read the entry's bytes in its archive for that path. A
/// folder overlay needs nothing. Throws when a sound file is compressed in
/// its archive.
void mapSliceAudio(String slice) {
  if (!_mapped.add(slice)) return;
  try {
    sliceFiles(slice, 'audio', recursive: true).forEach(_map);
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
    final overlay = _packedOverlayOf(dir);
    if (overlay == null) continue;
    try {
      for (final e in overlayEntries(
        overlay,
        dir.substring(overlay.length + 1),
        recursive: true,
      )) {
        if (e.file case final f?) _map(f);
      }
    } on StateError {
      _mappedBanks.remove(dir);
      rethrow;
    }
  }
}

/// The packed overlay folder that holds the path [path], or null when the
/// path is in a folder overlay or in no overlay.
String? _packedOverlayOf(String path) {
  for (var cut = path.lastIndexOf('/'); cut > 0;) {
    final dir = path.substring(0, cut);
    if (PackedLayer.at(dir) != null) return dir;
    if (File('$dir/${SliceOverlays.metadataFile}').existsSync()) return null;
    cut = path.lastIndexOf('/', cut - 1);
  }
  return null;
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
