// Small worlds of boxes for the tests.
import 'dart:typed_data';

import 'package:mcsm_space/mcsm_space.dart';
import 'package:vector_math/vector_math_64.dart';

/// Returns the sides of a box between two corners, with fronts to the outside.
SpaceSurface box(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1, {
  int kind = SpaceKind.solid,
}) {
  final positions = <double>[], indices = <int>[];
  void side(List<double> corners) {
    final b = positions.length ~/ 3;
    positions.addAll(corners);
    indices.addAll([b, b + 1, b + 2, b, b + 2, b + 3]);
  }

  side([x0, y1, z0, x0, y1, z1, x1, y1, z1, x1, y1, z0]);
  side([x0, y0, z0, x1, y0, z0, x1, y0, z1, x0, y0, z1]);
  side([x1, y0, z0, x1, y1, z0, x1, y1, z1, x1, y0, z1]);
  side([x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0]);
  side([x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1]);
  side([x0, y0, z0, x0, y1, z0, x1, y1, z0, x1, y0, z0]);
  return (
    positions: Float32List.fromList(positions),
    indices: Uint32List.fromList(indices),
    normals: null,
    kind: kind,
    cutOut: false,
  );
}

/// Returns a flat sheet at the height [y], such as the surface of a liquid.
SpaceSurface sheet(
  double x0,
  double z0,
  double x1,
  double z1,
  double y, {
  int kind = SpaceKind.solid,
}) => (
  positions: Float32List.fromList([
    ...[x0, y, z0, x0, y, z1],
    ...[x1, y, z1, x1, y, z0],
  ]),
  indices: Uint32List.fromList([0, 1, 2, 0, 2, 3]),
  normals: null,
  kind: kind,
  cutOut: false,
);

/// Cuts [surfaces] with a ground of 32 x 32 units at the height 0, unless
/// [ground] is false.
SpaceGrid world(List<SpaceSurface> surfaces, {bool ground = true}) => cutSpace(
  [if (ground) box(0, -2, 0, 32, 0, 32), ...surfaces],
  low: Vector3(0, -8, 0),
  high: Vector3(32, 16, 32),
)!;
