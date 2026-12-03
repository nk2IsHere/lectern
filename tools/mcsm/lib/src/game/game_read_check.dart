// The full check of a game folder that the player's Ready tab runs: every
// file of every overlay read whole, which checks each archive entry's CRC.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// Reads every file of each overlay of the game folder [game] whole, in the
/// overlays' order, and prints `progress: <i>/<n> <overlay> checking` before
/// each overlay to [out]. Returns the files that could not be read, each
/// with the reason, the first [keep] of them.
List<String> readEveryFile(String game, StringSink out, {int keep = 20}) {
  final overlays = [
    for (final d in listSlashed(Directory(game)).whereType<Directory>())
      if (SliceOverlays.metadataOf(d.path) != null) baseNameOf(d.path),
  ]..sort();
  final bad = <String>[];
  var files = 0, bytes = 0;
  for (final (i, o) in overlays.indexed) {
    out.writeln('progress: ${i + 1}/${overlays.length} $o checking');
    for (final e in overlayEntries('$game/$o', '', recursive: true)) {
      final f = e.file;
      if (f == null) continue;
      try {
        bytes += f.bytes().length;
        files++;
      } on Object catch (x) {
        if (bad.length < keep) bad.add('$o/${e.rel}: $x');
      }
    }
  }
  out.writeln(
    'game: $files files read (${bytes ~/ (1 << 20)} MB), '
    '${bad.isEmpty ? 'none damaged' : '${bad.length} damaged'}',
  );
  return bad;
}
