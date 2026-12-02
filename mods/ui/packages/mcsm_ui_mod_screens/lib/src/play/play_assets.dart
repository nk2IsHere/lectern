// The meshes and textures that the play screens draw, read at run time from
// season overlays of the game folder as the slicer converted them: meshes as
// `meshes/<name>.glb` (or a skinned one as `rigs/<name>.glb`), textures as
// `textures/<name>.png`.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import 'ui_mesh.dart';

/// The play screens' meshes and textures. A lookup of one not yet read
/// starts its read and answers null; [changed] fires when a read ends.
final class PlayAssets {
  /// [roots] are season overlay folders, the first first: S2's, which
  /// gives the look, then the session's own season.
  PlayAssets(this.roots);

  /// The one set of [roots] in this isolate.
  static PlayAssets of(List<String> roots) =>
      _sets[roots.join('\n')] ??= PlayAssets(roots); // alloc: a set's first use

  static final _sets = <String, PlayAssets>{};

  final List<String> roots;

  /// Counts the reads that ended.
  final changed = ValueNotifier<int>(0);

  final _meshes = <String, UiMesh?>{};
  final _images = <String, ui.Image?>{};
  final _pendingImages = <String>{};

  /// The mesh [name] (its stem; `.d3dmesh` or `.glb` allowed).
  UiMesh? mesh(String name) {
    final stem = stemOf(name);
    if (_meshes.containsKey(stem)) return _meshes[stem];
    // A prompt shows for a few frames only (S1's curved QTE arrow): the
    // mesh is read at once and its textures start to load with it.
    _readMeshNow(stem);
    return _meshes[stem];
  }

  // alloc-cold: a mesh's first use
  void _readMeshNow(String stem) {
    final f = _find('meshes/$stem.glb') ?? _find('rigs/$stem.glb');
    final materials = _find('materials/$stem.d3dmesh.gltf');
    final m = _meshes[stem] = f == null
        ? null
        : UiMesh.parse(
            f.readAsBytesSync(),
            materials: materials?.readAsStringSync(),
          );
    for (final p in m?.parts ?? const <UiMeshPart>[]) {
      if (p.texture case final t?) image(t);
    }
  }

  /// Whether the mesh [name] was looked for and none of the roots holds it.
  bool missing(String name) {
    final stem = stemOf(name);
    return _meshes.containsKey(stem) && _meshes[stem] == null;
  }

  /// Whether the texture [name] was looked for and none of the roots holds
  /// it.
  bool missingImage(String name) {
    final stem = stemOf(name);
    return _images.containsKey(stem) && _images[stem] == null;
  }

  /// The texture [name] (its stem).
  ui.Image? image(String name) {
    final stem = stemOf(name);
    if (_images.containsKey(stem)) return _images[stem];
    if (_pendingImages.add(stem)) {
      reads.start();
      unawaited(_readImage(stem).whenComplete(reads.end));
    }
    return null;
  }

  /// The texture reads of [image] in every set that have not ended.
  static final reads = ReadCount();

  /// [name] without its folder and a mesh or texture extension.
  static String stemOf(String name) =>
      _stems[name] ??= _stem(name); // alloc: a name's first use

  static final _stems = <String, String>{};

  /// [name] in lower case.
  static String lowerOf(String name) =>
      _lower[name] ??= name.toLowerCase(); // alloc: a name's first use

  static final _lower = <String, String>{};

  static String _stem(String name) {
    var s = name.split('/').last;
    final lower = s.toLowerCase();
    for (final ext in const ['.d3dmesh', '.glb', '.d3dtx', '.png']) {
      if (lower.endsWith(ext)) {
        s = s.substring(0, s.length - ext.length);
        break;
      }
    }
    return s;
  }

  File? _find(String rel) {
    for (final r in roots) {
      final f = File('$r/$rel');
      if (f.existsSync()) return f;
    }
    // The game's names ignore case (S1's alternate QTE key meshes
    // `ui_action_promptKeyboardq`), which a volume that keeps case does
    // not.
    final cut = rel.lastIndexOf('/');
    final name = rel.substring(cut + 1).toLowerCase();
    for (final r in roots) {
      final dir = '$r/${rel.substring(0, cut)}';
      final byLower = _listed[dir] ??= {
        for (final e
            in Directory(dir).existsSync()
                ? Directory(dir).listSync()
                : const <FileSystemEntity>[])
          e.path.substring(e.path.lastIndexOf('/') + 1).toLowerCase(): e.path,
      };
      if (byLower[name] case final p?) return File(p);
    }
    return null;
  }

  /// Each folder's files by their names in lower case, listed once.
  static final _listed = <String, Map<String, String>>{};

  Future<void> _readImage(String stem) async {
    final f = _find('textures/$stem.png');
    ui.Image? image;
    if (f != null) {
      try {
        final codec = await ui.instantiateImageCodec(await f.readAsBytes());
        image = (await codec.getNextFrame()).image;
        codec.dispose();
      } on Exception {
        image = null;
      }
    }
    _images[stem] = image;
    changed.value++;
  }

  /// Reads [meshes] and their textures, and [textures]; completes when all
  /// reads ended (tests and captures).
  Future<void> preload({
    Iterable<String> meshes = const [],
    Iterable<String> textures = const [],
  }) async {
    for (final m in meshes) {
      final stem = stemOf(m);
      if (!_meshes.containsKey(stem)) _readMeshNow(stem);
      for (final p in _meshes[stem]?.parts ?? const <UiMeshPart>[]) {
        final t = p.texture;
        if (t != null && !_images.containsKey(t)) await _readImage(t);
      }
    }
    for (final t in textures) {
      final stem = stemOf(t);
      if (!_images.containsKey(stem)) await _readImage(stem);
    }
  }
}
