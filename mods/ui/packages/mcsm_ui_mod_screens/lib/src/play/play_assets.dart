// The meshes and textures that the play screens draw, read at run time from
// season overlays of the game folder as the slicer converted them: meshes as
// `meshes/<name>.glb` (or a skinned one as `rigs/<name>.glb`), textures as
// `textures/<name>.ktx2`.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'ui_mesh.dart';

/// The play screens' meshes and textures. A lookup of one not yet read
/// starts its read and answers null; [changed] fires when a read ends.
final class PlayAssets {
  /// [roots] are season overlay folders, the first first: S2's, which
  /// gives the look, then the session's own season.
  PlayAssets(this.roots) : _stack = _stackOf(roots);

  /// The one set of [roots] in this isolate.
  /// A change of the player's mods gives a new one, for its texture packs.
  static PlayAssets of(List<String> roots) {
    final key = roots.join('\n');
    final have = _sets[key];
    if (have != null && identical(have._stack, _stackOf(roots))) return have;
    return _sets[key] = PlayAssets(roots); // alloc: a set's first use
  }

  static final _sets = <String, PlayAssets>{};

  static SliceOverlays? _stackOf(List<String> roots) =>
      roots.isEmpty ? null : SliceOverlays.of(roots.first);

  /// The overlays of the first of [roots] as this set read them.
  final SliceOverlays? _stack;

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
        : UiMesh.parse(f.bytes(), materials: materials?.readAsString());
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
    for (final ext in const ['.d3dmesh', '.glb', '.d3dtx', '.ktx2', '.png']) {
      if (lower.endsWith(ext)) {
        s = s.substring(0, s.length - ext.length);
        break;
      }
    }
    return s;
  }

  GameFile? _find(String rel) {
    for (final r in roots) {
      if (overlayGameFile(r, rel) case final f?) return f;
    }
    // The game's names ignore case (S1's alternate QTE key meshes
    // `ui_action_promptKeyboardq`), which a volume that keeps case does
    // not.
    final cut = rel.lastIndexOf('/');
    final name = rel.substring(cut + 1).toLowerCase();
    for (final r in roots) {
      final folder = rel.substring(0, cut);
      final byLower = _listed['$r/$folder'] ??= _byLower(r, folder);
      if (byLower[name] case final f?) return f;
    }
    return null;
  }

  /// Each folder's files by their names in lower case, listed once.
  static final _listed = <String, Map<String, GameFile>>{};

  static Map<String, GameFile> _byLower(String root, String folder) {
    final out = <String, GameFile>{};
    for (final e in overlayEntries(root, folder)) {
      final f = e.file;
      if (f != null) out[f.baseName.toLowerCase()] = f;
    }
    return out;
  }

  Future<void> _readImage(String stem) async {
    // A converted texture is a KTX2 file; the UI mod's own art (the pads'
    // glyphs and the prompts' stones) is a PNG.
    // A texture pack of the player's replaces either.
    final f =
        [for (final r in roots) ?packTextureFile(r, stem)].firstOrNull ??
        _find(texturePath(stem)) ??
        _find(modArtPath(stem));
    // A texture that no root holds answers after the paint that asked for
    // it, which [changed] would otherwise mark during that paint.
    _images[stem] = f == null
        ? await Future<ui.Image?>.value()
        : await decodeTextureImage(f);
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
