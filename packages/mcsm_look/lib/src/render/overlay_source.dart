import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

/// The files of the folder [prefix] of the overlay folder [dir] itself, of
/// either form: a packed overlay's loose files over its archive's entries
/// (the overlay archives spec in docs/superpowers/specs). A layer that a
/// split made reads its episode's base after its own files ([ownStack]). A
/// folder that is no overlay reads as a plain folder. The label is the path
/// the folder has on disk or would have there.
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

  static final _stacks = <String, List<String>>{};

  /// [dir] and the base that it lies on, read once in this isolate.
  List<String> get _dirs =>
      _stacks[dir] ??= ownStack(dir); // alloc: once per overlay

  // alloc-cold: a file looked up once by its reader.
  /// The file [rel], or null.
  GameFile? file(String rel) {
    for (final d in _dirs) {
      if (overlayGameFile(d, _p(rel)) case final f?) return f;
    }
    return null;
  }

  GameFile _need(String rel) =>
      file(rel) ?? (throw StateError('no ${_p(rel)} in $dir'));

  @override
  bool exists(String rel) => file(rel) != null;

  // alloc-cold: a file read once by its reader.
  @override
  Uint8List read(String rel) => _need(rel).bytes();

  // alloc-cold: a file read once by its reader.
  @override
  Future<Uint8List> readAsync(String rel) => _need(rel).bytesAsync();

  @override
  Uint8List Function() reader(String rel) => _need(rel).bytes;

  // alloc-cold: a folder listed once.
  @override
  List<String> folders(String rel) => {
    for (final d in _dirs)
      for (final e in overlayEntries(d, _p(rel)))
        if (e.file == null) e.rel.substring(e.rel.lastIndexOf('/') + 1),
  }.toList();

  // alloc-cold: a folder listed once.
  @override
  List<String> files(String rel) {
    final from = _p(rel);
    final cut = from.isEmpty ? 0 : from.length + 1;
    return {
      for (final d in _dirs)
        for (final e in overlayEntries(d, from, recursive: true))
          if (e.file != null) e.rel.substring(cut),
    }.toList();
  }

  @override
  OverlaySource at(String rel) => OverlaySource(dir, _p(rel));
}

// alloc-cold: once per run that draws a slice.
/// The cooked cache of the overlay folder [slice] in either form, or null.
/// The cache of a season on Minecraft2.exe is the one that `pulledSource`
/// finds. A cache of a season on GameApp.exe holds no programs, as its
/// programs are the app's, and is whole when every scene's `cooked.json` is
/// of [cookVersion].
FileSource? slicePulledSource(String slice) {
  final s = OverlaySource(slice);
  if (sliceEngine(slice) == TracedExe.minecraft2) return pulledSource(s);
  final dir = s.at('cooked');
  var scenes = 0;
  for (final d in dir.folders('')) {
    final f = '$d/cooked.json';
    if (!dir.exists(f)) continue;
    final j = jsonDecode(utf8.decode(dir.read(f)));
    if (j is! Map || j['version'] != cookVersion) return null;
    scenes++;
  }
  return scenes == 0 ? null : dir;
}
