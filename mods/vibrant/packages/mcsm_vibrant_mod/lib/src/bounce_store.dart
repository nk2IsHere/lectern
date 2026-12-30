// The cut scenes of the bounce light on disk, in the player's data folder.
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' show NativeBytes;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_gi/prismarine_gi.dart';
import 'package:vector_math/vector_math_64.dart';

import 'bounce_grid.dart';
import 'bounce_volume.dart';

/// The copies of scenes in the folder [root], a file for each scene and for
/// everything that it was cut from.
class BounceStore {
  BounceStore(
    String root, {
    Future<int?> Function(String path) freeBytes = freeDiskBytes,
  }) : _files = KeptFiles(
         root,
         version: version,
         most: most,
         freeBytes: freeBytes,
       );
  final KeptFiles _files;
  String get root => _files.root;

  /// The form of the files and of the cells in them. Another one leaves the
  /// files of the last behind, which [write] deletes.
  static const version = 6;

  /// The bytes of all files at most. The oldest go first. A scene takes 5 MB in
  /// the mean and 12 at most, thus both seasons have room.
  static const most = 1024 * 1024 * 1024;

  /// The numbers before the words of a file.
  static const _counts = 14, _places = 14, _magic = 0x43454c4c;

  // alloc-cold: once per scene, in an isolate of its own.
  /// Returns the file's name for [set]. It changes with the meshes, their
  /// places, the materials, the box and the scene file, which gives the box of
  /// a set without one.
  static String nameOf(BounceSet set) {
    final h = KeptHash()..addText(set.materialsText);
    for (final v in boxOf(set) ?? const <num>[]) {
      h.addWords(Float32List(1)..[0] = v.toDouble());
    }
    h
      ..add(set.cells)
      ..add(set.probes)
      ..add(set.fileSizes.first);
    for (final (i, m) in set.meshes.indexed) {
      h
        ..addText(m.stem)
        ..addWords(m.world)
        ..add(set.fileSizes[i + 1]);
    }
    return '${set.scene}-$h';
  }

  // alloc-cold: as above.
  /// Returns the copy [name], or null without a whole one.
  BounceCopy? read(String name) => switch (_files.read(name)) {
    final all? => copyOf(all),
    null => null,
  };

  // alloc-cold: as above.
  /// Returns the bytes of the copy [name], or null without a whole one.
  Uint8List? readBytes(String name) => switch (_files.read(name)) {
    final all? when copyOf(all) != null => all,
    _ => null,
  };

  // alloc-cold: as above.
  /// Returns the copy in the bytes [all] of a file, or null when they are no
  /// whole one. It shares their memory.
  static BounceCopy? copyOf(Uint8List all) {
    const placesAt = _counts * 4, wordsAt = placesAt + _places * 8;
    if (all.length < wordsAt) return null;
    final n = Int32List.sublistView(all, 0, placesAt);
    if (n[0] != _magic || n[1] != version) return null;
    final p = Float64List.sublistView(all, placesAt, wordsAt);
    final probesAt = wordsAt + n[12] * 4;
    if (all.length != probesAt + n[13] * 4) return null;
    final grid = BounceGrid(
      origin: Vector3(p[0], p[1], p[2]),
      cell: p[3],
      nx: n[2],
      ny: n[3],
      nz: n[4],
      words: _shared(
        Uint32List.sublistView(all, wordsAt, probesAt),
        all,
        wordsAt,
      ),
      marksAt: n[5],
      sidesAt: n[6],
      sides: n[7],
      low: Vector3(p[8], p[9], p[10]),
      high: Vector3(p[11], p[12], p[13]),
    );
    return (
      grid: grid,
      probes: GiVolume(
        origin: grid.origin,
        cell: grid.cell,
        nx: grid.nx,
        ny: grid.ny,
        nz: grid.nz,
        voxels: grid.words,
        probeOrigin: Vector3(p[4], p[5], p[6]),
        spacing: p[7],
        px: n[8],
        py: n[9],
        pz: n[10],
        probes: _shared(Float32List.sublistView(all, probesAt), all, probesAt),
        activeCount: n[11],
      ),
    );
  }

  static final _bytes = Expando<Uint8List>();

  // alloc-cold: as above.
  /// Notes the bytes behind [list], which begins at [from] of [all], when all are
  /// outside of the heap.
  static T _shared<T extends TypedData>(T list, Uint8List all, int from) {
    if (NativeBytes.addressOf(all) != null) {
      _bytes[list] = NativeBytes.part(all, from, list.lengthInBytes);
    }
    return list;
  }

  // alloc-cold: as above.
  /// The bytes of [list], a list of a copy, as Lectern takes them best.
  static Uint8List bytesOf(TypedData list) =>
      _bytes[list] ?? Uint8List.sublistView(list);

  // alloc-cold: as above.
  /// Keeps [copy] as [name]. A folder that cannot be written and a disk with
  /// little space keep nothing.
  Future<void> write(String name, BounceCopy copy) =>
      _files.write(name, partsOf(copy));

  // alloc-cold: as above.
  /// Returns the parts of the file of [copy] in their order.
  static List<TypedData> partsOf(BounceCopy copy) {
    final g = copy.grid, v = copy.probes;
    final head = Int32List.fromList([
      _magic, version, g.nx, g.ny, g.nz, g.marksAt, g.sidesAt, g.sides, //
      v.px, v.py, v.pz, v.activeCount, g.words.length, v.probes.length,
    ]);
    final places = Float64List.fromList([
      g.origin.x, g.origin.y, g.origin.z, g.cell, //
      v.probeOrigin.x, v.probeOrigin.y, v.probeOrigin.z, v.spacing, //
      g.low.x, g.low.y, g.low.z, g.high.x, g.high.y, g.high.z,
    ]);
    return [head, places, g.words, v.probes];
  }
}
