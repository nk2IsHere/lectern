// The space of a scene with its floors and steps in memory.
import 'dart:typed_data';

import 'space_floors.dart';
import 'space_grid.dart';
import 'space_light.dart';
import 'space_ways.dart';

/// The space of a scene.
final class SceneSpace {
  SceneSpace(this.grid, this.floors, this.walkers, this.links, {this.light});

  final SpaceGrid grid;
  final SpaceFloors floors;

  /// The kinds of walkers with the steps of each.
  final List<SpaceWalker> walkers;
  final List<Int32List> links;

  /// The baked light on the floors, or null for a scene without light maps.
  final SpaceLight? light;

  // alloc-cold: once per place that a mod sets up.
  /// Returns the ways of the walker [w] of [walkers], with fields of their own.
  SpaceWays ways({int w = 0, int never = PlaceMark.lava, int only = 0}) =>
      SpaceWays(floors, links[w], never: never, only: only);

  /// The numbers before the lists of a file.
  static const _counts = 12, _places = 5, _magic = 0x43415053;

  // alloc-cold: once per scene, off the frame.
  /// The parts of the file of this space, whose bytes [read] takes.
  List<TypedData> parts() {
    final g = grid, f = floors;
    return [
      Int32List.fromList([
        _magic, g.bx, g.by, g.bz, g.bricks.length, f.nx, f.nz, f.count, //
        walkers.length, light == null ? 0 : 1, 0, 0,
      ]),
      Float64List.fromList([g.x0, g.y0, g.z0, g.cell, f.spacing]),
      for (final w in walkers) Float64List.fromList([w.up, w.down]),
      g.index,
      f.first,
      f.heights,
      f.rooms,
      ...links,
      g.bricks,
      f.marks,
      ?light?.bytes,
    ];
  }

  // alloc-cold: once per place that a mod sets up.
  /// The bytes of [parts] in one list.
  Uint8List bytes() {
    final all = BytesBuilder(copy: false);
    for (final p in parts()) {
      all.add(Uint8List.sublistView(p));
    }
    return all.takeBytes();
  }

  // alloc-cold: as above.
  /// Reads the bytes of [parts], or returns null for others. The space shows
  /// [all] and does not copy it.
  static SceneSpace? read(Uint8List all) {
    if (all.length < _counts * 4 + _places * 8) return null;
    var at = 0;
    int next(int bytes) => (at += bytes) - bytes;
    Int32List ints(int n) => Int32List.sublistView(all, next(n * 4), at);
    Float32List floats(int n) => Float32List.sublistView(all, next(n * 4), at);
    Float64List doubles(int n) => Float64List.sublistView(all, next(n * 8), at);
    Uint8List bytes(int n) => Uint8List.sublistView(all, next(n), at);
    final [magic, bx, by, bz, bricks, nx, nz, count, kinds, lit, _, _] = ints(
      _counts,
    );
    if (magic != _magic) return null;
    final size =
        _counts * 4 +
        _places * 8 +
        kinds * (16 + count * 32) +
        (bx * by * bz + nx * nz + 1 + count * 2) * 4 +
        bricks +
        count * (1 + 3 * lit);
    if (all.length != size) return null;
    final [x0, y0, z0, cell, spacing] = doubles(_places);
    final walkers = [
      for (var i = 0; i < kinds; i++)
        if (doubles(2) case [final up, final down]) (up: up, down: down),
    ];
    final index = ints(bx * by * bz), first = ints(nx * nz + 1);
    final heights = floats(count), rooms = floats(count);
    final links = [for (var i = 0; i < kinds; i++) ints(count * 8)];
    return SceneSpace(
      SpaceGrid(
        x0: x0,
        y0: y0,
        z0: z0,
        cell: cell,
        bx: bx,
        by: by,
        bz: bz,
        index: index,
        bricks: bytes(bricks),
      ),
      SpaceFloors(
        x0: x0,
        z0: z0,
        spacing: spacing,
        nx: nx,
        nz: nz,
        first: first,
        heights: heights,
        rooms: rooms,
        marks: bytes(count),
      ),
      walkers,
      links,
      light: lit == 0 ? null : SpaceLight(bytes(count * 3)),
    );
  }
}
