// The light of a glowing column, such as the beam of a beacon, for the lamps of
// a build-time mod's look. A place takes the light of the point of the column
// that is nearest to it (bodies/lamp_beam.glsl).
import 'dart:math' as math;
import 'dart:typed_data';

/// How much more a beam counts than a lamp of its strength when the lamps of a
/// frame are chosen. It lights much more of a scene, and a pool of lava with its
/// many lamps would else take the place of every beam.
const beamWeight = 8.0;

/// The lamp of a column of light in the box [box], its least and then its
/// greatest corner, in the layout of `lampPlaces`. Its place is the lower end of
/// the box's longest axis and its direction is the way to the other end.
// alloc-cold: once per mesh of a beam.
Float32List beamPlaces(List<double> box) {
  final size = [for (var k = 0; k < 3; k++) box[3 + k] - box[k]];
  var axis = 1;
  for (var k = 0; k < 3; k++) {
    if (size[k] > size[axis]) axis = k;
  }
  return Float32List.fromList([
    for (var k = 0; k < 3; k++) k == axis ? box[k] : (box[k] + box[3 + k]) / 2,
    for (var k = 0; k < 3; k++) k == axis ? size[k] : 0,
    math.min(size[(axis + 1) % 3], size[(axis + 2) % 3]) / 2,
    1,
  ]);
}

/// The square of the distance between the place [px], [py], [pz] and the column
/// from [at] along [way].
double beamDistance2(
  List<double> at,
  List<double> way,
  double px,
  double py,
  double pz,
) {
  final x = px - at[0], y = py - at[1], z = pz - at[2];
  final wx = way[0], wy = way[1], wz = way[2];
  final length2 = wx * wx + wy * wy + wz * wz;
  var t = length2 > 0 ? (x * wx + y * wy + z * wz) / length2 : 0.0;
  t = t < 0
      ? 0
      : t > 1
      ? 1
      : t;
  final dx = x - t * wx, dy = y - t * wy, dz = z - t * wz;
  return dx * dx + dy * dy + dz * dz;
}

/// Whether the light with the reach [reach] of the column from [at] along [way]
/// can meet the view with the six frustum [planes], each a normal that looks
/// inside and a distance.
bool beamInView(
  Float64List planes,
  List<double> at,
  List<double> way,
  double reach,
) {
  for (var p = 0; p < 24; p += 4) {
    final a = planes[p], b = planes[p + 1], c = planes[p + 2];
    final low = at[0] * a + at[1] * b + at[2] * c + planes[p + 3];
    final along = way[0] * a + way[1] * b + way[2] * c;
    if (low + (along > 0 ? along : 0) < -reach) return false;
  }
  return true;
}
