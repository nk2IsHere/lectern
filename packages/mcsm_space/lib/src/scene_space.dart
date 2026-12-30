// The space of a scene with its floors and steps, on the disk and in memory.
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:lectern_mod/space.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'mesh_parts.dart';
import 'space_light.dart';
import 'space_set.dart';

// alloc-cold: once per scene, off the frame.
/// Cuts [set] and finds its floors and steps. Returns null for a set without a
/// surface in its box.
SceneSpace? cutSceneSpace(SpaceSet set) {
  final lit = <MeshPart>[], grid = cutSpaceSet(set, lit: lit);
  if (grid == null) return null;
  final floors = SpaceFloors.of(grid);
  return SceneSpace(grid, floors, set.walkers, [
    for (final w in set.walkers) SpaceWays.linksOf(floors, grid, w),
  ], light: readSpaceLight(set.folder, lit, floors));
}

/// The spaces of scenes in the folder [root], a file for each set.
final class SpaceStore {
  SpaceStore(
    String root, {
    Future<int?> Function(String path) freeBytes = freeDiskBytes,
  }) : _files = KeptFiles(
         root,
         version: version,
         most: most,
         freeBytes: freeBytes,
       );
  final KeptFiles _files;

  /// The form of the files and of what is in them. Another one leaves the files
  /// of the last behind, which the next space that is kept deletes.
  static const version = 3;

  /// The bytes of all files at most. A space takes 0.2 to 0.6 MB.
  static const most = 256 * 1024 * 1024;

  // alloc-cold: once per scene.
  /// Returns the file's name for [set]. It changes with everything that the
  /// space depends on.
  static String nameOf(SpaceSet set) {
    final h = KeptHash()
      ..addWords(Float64List.fromList([...set.box, set.cell]));
    for (final w in set.walkers) {
      h.addWords(Float64List.fromList([w.up, w.down]));
    }
    for (final r in set.rules) {
      h.addText('${r.kind} ${r.textures.join(' ')}');
    }
    for (final m in set.meshes) {
      h
        ..addText(m.stem)
        ..addWords(m.world)
        ..add(_lengthOf(set.folder, m.stem));
    }
    return '$h';
  }

  // alloc-cold: as above.
  /// The bytes of the file that `readMeshParts` reads for [stem].
  static int _lengthOf(String folder, String stem) =>
      (sliceGameFile(folder, 'meshes/$stem.glb') ??
              sliceGameFile(folder, 'rigs/$stem.glb'))
          ?.length ??
      0;

  // alloc-cold: as above.
  /// Returns the space of [set] from the disk, or null without its file.
  SceneSpace? read(SpaceSet set) => switch (_files.read(nameOf(set))) {
    final all? => SceneSpace.read(all),
    _ => null,
  };

  // alloc-cold: as above.
  /// Keeps the space [space] of [set].
  Future<void> write(SpaceSet set, SceneSpace space) =>
      _files.write(nameOf(set), space.parts());

  // alloc-cold: as above, in an isolate of its own.
  /// Returns the space of [set] from the disk, or cuts and keeps it.
  Future<SceneSpace?> load(SpaceSet set) async {
    if (read(set) case final had?) return had;
    final made = cutSceneSpace(set);
    if (made != null) await write(set, made);
    return made;
  }
}

/// The last spaces that a session asked for. Nothing is read or cut before a
/// [prepare] or a [take].
final class SceneSpaces {
  /// The spaces are kept on the disk in [root], by default a folder of the
  /// player's data.
  SceneSpaces({String? root}) : _root = root;
  final String? _root;

  /// The spaces by their file's name, the last one used at the end.
  final _ready = <String, SceneSpace?>{};
  final _loading = <String>{};
  static const _kept = 3;

  String get _folder => _root ?? mcsmPath('cache/space');

  // alloc-cold: once per place that a mod sets up.
  /// Starts to load the space of [set] in an isolate. A mod calls it early, for
  /// example as the scene of a fight opens.
  void prepare(SpaceSet set) {
    final name = SpaceStore.nameOf(set);
    if (_ready.containsKey(name) || !_loading.add(name)) return;
    _inIsolate(_folder, set).then(
      (s) {
        // A take in the meantime has its own copy already.
        if (_loading.remove(name)) _keep(name, s);
      },
      onError: (Object _) {
        _loading.remove(name);
      },
    );
  }

  // alloc-cold: as above.
  /// The isolate gets these two alone and not the spaces in memory.
  static Future<SceneSpace?> _inIsolate(String folder, SpaceSet set) =>
      Isolate.run(() => SpaceStore(folder).load(set));

  // alloc-cold: as above.
  /// Returns the space of [set], or null for a set without a surface. A space
  /// that is not there yet is loaded before this returns, which takes 10 to 30
  /// ms from the disk and up to half a second for a cut. Thus the tick that has
  /// the space does not depend on the speed of the computer.
  SceneSpace? take(SpaceSet set) {
    final name = SpaceStore.nameOf(set);
    if (_ready.containsKey(name)) {
      final had = _ready.remove(name);
      _ready[name] = had;
      return had;
    }
    _loading.remove(name);
    final store = SpaceStore(_folder);
    final had = store.read(set);
    if (had != null) return _keep(name, had);
    final made = cutSceneSpace(set);
    if (made != null) store.write(set, made).ignore();
    return _keep(name, made);
  }

  SceneSpace? _keep(String name, SceneSpace? space) {
    _ready[name] = space;
    while (_ready.length > _kept) {
      _ready.remove(_ready.keys.first);
    }
    return space;
  }
}

// alloc-cold: once per place that a mod sets up.
/// Returns [set] as bytes for a snapshot, without its folder and its rules. A
/// scene can change after its space was cut, thus a snapshot needs the parts.
Uint8List spaceSetToBytes(SpaceSet set) {
  final out = BytesBuilder(copy: false);
  void add(TypedData d) => out.add(Uint8List.sublistView(d));
  add(Float64List.fromList([...set.box, set.cell]));
  add(
    Int32List.fromList([
      set.walkers.length,
      set.meshes.length,
      for (final m in set.meshes) utf8.encode(m.stem).length,
    ]),
  );
  for (final w in set.walkers) {
    add(Float64List.fromList([w.up, w.down]));
  }
  for (final m in set.meshes) {
    add(m.world);
  }
  for (final m in set.meshes) {
    out.add(utf8.encode(m.stem));
  }
  return out.takeBytes();
}

// alloc-cold: once per restore.
/// Reads the bytes of [spaceSetToBytes] with the data in [folder] and [rules].
SpaceSet spaceSetFromBytes(
  Uint8List bytes, {
  required String folder,
  required List<SpaceRule> rules,
}) {
  final d = ByteData.sublistView(bytes);
  var at = 0;
  double f64() => d.getFloat64((at += 8) - 8, Endian.little);
  int i32() => d.getInt32((at += 4) - 4, Endian.little);
  final box = [for (var i = 0; i < 6; i++) f64()], cell = f64();
  final walkers = i32(), meshes = i32();
  final lengths = [for (var i = 0; i < meshes; i++) i32()];
  final kinds = [for (var i = 0; i < walkers; i++) (up: f64(), down: f64())];
  final worlds = [
    for (var i = 0; i < meshes; i++)
      Float32List.fromList([
        for (var k = 0; k < 16; k++) d.getFloat32((at += 4) - 4, Endian.little),
      ]),
  ];
  return (
    folder: folder,
    rules: rules,
    box: box,
    cell: cell,
    walkers: kinds,
    meshes: [
      for (final (i, n) in lengths.indexed)
        (
          stem: utf8.decode(Uint8List.sublistView(bytes, (at += n) - n, at)),
          world: worlds[i],
        ),
    ],
  );
}
