import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// The files of the folder [prefix] of the overlay folder [dir] itself, of
/// either form: a packed overlay's loose files over its archive's entries
/// (the overlay archives spec in docs/superpowers/specs). A folder that is
/// no overlay reads as a plain folder. The label is the path the folder has
/// on disk or would have there.
final class OverlaySource implements FileSource {
  const OverlaySource(this.dir, [this.prefix = '']);

  final String dir;
  final String prefix;

  @override
  String get label => prefix.isEmpty ? dir : '$dir/$prefix';

  String _p(String rel) => prefix.isEmpty
      ? rel
      : rel.isEmpty
      ? prefix
      : '$prefix/$rel';

  // alloc-cold: a file looked up once by its reader.
  /// The file [rel], or null.
  GameFile? file(String rel) => overlayGameFile(dir, _p(rel));

  GameFile _need(String rel) =>
      file(rel) ?? (throw StateError('no ${_p(rel)} in $dir'));

  @override
  bool exists(String rel) => file(rel) != null;

  // alloc-cold: a file read once by its reader.
  @override
  Uint8List read(String rel) => _need(rel).bytes();

  // alloc-cold: a file read once by its reader.
  /// Reads a file on disk on dart:io's threads and an archive's entry on a
  /// worker isolate.
  @override
  Future<Uint8List> readAsync(String rel) {
    final f = _need(rel);
    return f.packed
        ? Isolate.run(f.bytes, debugName: 'overlay read')
        : f.bytesAsync();
  }

  @override
  Uint8List Function() reader(String rel) => _need(rel).bytes;

  // alloc-cold: a folder listed once.
  @override
  List<String> folders(String rel) => [
    for (final e in overlayEntries(dir, _p(rel)))
      if (e.file == null) e.rel.substring(e.rel.lastIndexOf('/') + 1),
  ];

  // alloc-cold: a folder listed once.
  @override
  List<String> files(String rel) {
    final from = _p(rel);
    final cut = from.isEmpty ? 0 : from.length + 1;
    return [
      for (final e in overlayEntries(dir, from, recursive: true))
        if (e.file != null) e.rel.substring(cut),
    ];
  }

  @override
  OverlaySource at(String rel) => OverlaySource(dir, _p(rel));
}

// alloc-cold: once per run that draws a slice.
/// The cooked cache of the overlay folder [slice] as `pulledSource` finds
/// it, in either form, or null.
FileSource? slicePulledSource(String slice) =>
    pulledSource(OverlaySource(slice));
