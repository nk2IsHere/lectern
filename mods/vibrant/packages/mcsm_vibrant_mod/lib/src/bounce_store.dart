// The cut scenes of the bounce light on disk, in the player's data folder.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_gi/prismarine_gi.dart';
import 'package:vector_math/vector_math_64.dart';

import 'bounce_grid.dart';
import 'bounce_volume.dart';

/// The copies of scenes in the folder [root], a file for each scene and for
/// everything that it was cut from.
class BounceStore {
  BounceStore(this.root, {this.freeBytes = freeDiskBytes});
  final String root;

  /// Returns the free bytes on the disk of a path, or null when unknown.
  final Future<int?> Function(String path) freeBytes;

  /// The form of the files and of the cells in them. Another one leaves the
  /// files of the last behind, which [write] deletes.
  static const version = 6;

  /// The bytes of all files at most. The oldest go first. A scene takes 5 MB in
  /// the mean and 12 at most, thus both seasons have room.
  static const most = 1024 * 1024 * 1024;

  /// The bytes that stay free on the disk. With fewer no file is written.
  static const spare = 5 * 1024 * 1024 * 1024;

  /// The numbers before the words of a file.
  static const _counts = 14, _places = 14, _magic = 0x43454c4c;

  static final _zip = ZLibCodec(level: 1);

  String get _folder => '$root/cells-$version';

  // alloc-cold: once per scene, in an isolate of its own.
  /// Returns the file's name for [set]. It changes with the meshes, their
  /// places, the materials, the box and the scene file, which gives the box of
  /// a set without one.
  static String nameOf(BounceSet set) {
    var h = 0xcbf29ce484222325;
    void add(int v) => h = (h ^ v) * 0x100000001b3;
    void words(TypedData v) => Uint32List.sublistView(v).forEach(add);
    set.materialsText.codeUnits.forEach(add);
    for (final v in boxOf(set) ?? const <num>[]) {
      words(Float32List(1)..[0] = v.toDouble());
    }
    add(set.cells);
    add(set.probes);
    add(sliceGameFile(set.folder, 'scenes/${set.scene}.fscene')?.length ?? 0);
    for (final m in set.meshes) {
      m.stem.codeUnits.forEach(add);
      words(m.world);
      add(sliceGameFile(set.folder, 'meshes/${m.stem}.glb')?.length ?? 0);
    }
    String half(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return '${set.scene}-${half(h >>> 32)}${half(h)}';
  }

  // alloc-cold: as above.
  /// Returns the copy [name], or null without a whole one.
  BounceCopy? read(String name) {
    final file = File('$_folder/$name.z');
    if (!file.existsSync()) return null;
    try {
      final bytes = _zip.decode(file.readAsBytesSync());
      final all = Uint8List.fromList(bytes);
      const placesAt = _counts * 4, wordsAt = placesAt + _places * 8;
      if (all.length < wordsAt) return null;
      final n = Int32List.sublistView(all, 0, placesAt);
      if (n[0] != _magic || n[1] != version) return null;
      final p = Float64List.sublistView(all, placesAt, wordsAt);
      final probesAt = wordsAt + n[12] * 4;
      if (all.length != probesAt + n[13] * 4) return null;
      // The date of the last use, by which old files go.
      file.setLastModifiedSync(DateTime.now());
      final grid = BounceGrid(
        origin: Vector3(p[0], p[1], p[2]),
        cell: p[3],
        nx: n[2],
        ny: n[3],
        nz: n[4],
        words: Uint32List.sublistView(all, wordsAt, probesAt),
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
          probes: Float32List.sublistView(all, probesAt),
          activeCount: n[11],
        ),
      );
    } on Exception {
      return null;
    }
  }

  // alloc-cold: as above.
  /// Keeps [copy] as [name]. A folder that cannot be written and a disk with
  /// little space keep nothing.
  Future<void> write(String name, BounceCopy copy) async {
    if ((await freeBytes(root) ?? 0) < spare) return;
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
    final all = BytesBuilder(copy: false);
    for (final TypedData d in [head, places, g.words, v.probes]) {
      all.add(Uint8List.sublistView(d));
    }
    try {
      Directory(_folder).createSync(recursive: true);
      final to = '$_folder/$name.z', from = '$to.$pid.part';
      File(from).writeAsBytesSync(_zip.encode(all.takeBytes()));
      replaceFile(from, to);
      _tidy();
    } on FileSystemException {
      // The next visit cuts the scene again.
    }
  }

  // alloc-cold: as above.
  void _tidy() {
    for (final d in Directory(root).listSync().whereType<Directory>()) {
      final name = baseNameOf(slashed(d.path));
      if (name.startsWith('cells-') && name != 'cells-$version') {
        d.deleteSync(recursive: true);
      }
    }
    final files = [
      for (final f in Directory(_folder).listSync().whereType<File>())
        (file: f, stat: f.statSync()),
    ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    var bytes = 0;
    for (final f in files) {
      bytes += f.stat.size;
      if (bytes > most) f.file.deleteSync();
    }
  }
}
