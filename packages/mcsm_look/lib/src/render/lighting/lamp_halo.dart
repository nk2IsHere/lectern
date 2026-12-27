// The light of a halo of puffs around a thing that glows, for the lamps of a
// relit scene (builder/look_glow_lamps.dart).
import 'dart:math' as math;
import 'dart:typed_data';

/// Half of the width of a puff that counts as one.
const _size = 0.25;

/// The floats of a vertex and of a puff's six vertices, and the first one of a
/// vertex's colour.
const _vertex = 18, _puff = 6 * _vertex, _colour = 10;

/// Sums the [count] puffs of the particle quads [vertices] into [sum]. It gets
/// the mean place, the sum of the light in red, green and blue and the weight.
/// A puff counts by its area and its alpha. Returns false when none shines.
bool sumPuffs(Float32List vertices, int count, Float64List sum) {
  final v = vertices;
  for (var k = 0; k < 7; k++) {
    sum[k] = 0;
  }
  for (var q = 0; q + _puff <= v.length && q < count * _puff; q += _puff) {
    // The first and the third vertex are across from each other.
    final o = q + 2 * _vertex, c = q + _colour;
    final dx = v[o] - v[q], dy = v[o + 1] - v[q + 1], dz = v[o + 2] - v[q + 2];
    final area = (dx * dx + dy * dy + dz * dz) / (8 * _size * _size);
    final w = area * v[c + 3];
    if (!(w > 0)) continue;
    sum
      ..[0] += w * (v[q] + v[o]) / 2
      ..[1] += w * (v[q + 1] + v[o + 1]) / 2
      // The quads have z the other way round.
      ..[2] -= w * (v[q + 2] + v[o + 2]) / 2
      ..[3] += w * v[c]
      ..[4] += w * v[c + 1]
      ..[5] += w * v[c + 2]
      ..[6] += w;
  }
  final w = sum[6];
  if (w < 0.01) return false;
  for (var k = 0; k < 3; k++) {
    sum[k] /= w;
  }
  return true;
}

/// Moves each vertex of the particle quads [vertices] by [nearer] units towards
/// the camera at [ex], [ey] and [ez] in the quads' own frame, after a way of
/// [lower] units down. Without that a quad keeps its place and its size in the
/// view and is in front of what it stood in.
void bringNearer(
  Float32List vertices,
  double nearer,
  double ex,
  double ey,
  double ez, {
  double lower = 0,
}) {
  final v = vertices;
  for (var i = 0; i + _vertex <= v.length; i += _vertex) {
    final x = v[i] - ex, y = v[i + 1] - lower - ey, z = v[i + 2] - ez;
    // alloc: the argument of dart:math's functions is a num
    final long = math.sqrt(x * x + y * y + z * z);
    if (long <= 2 * nearer) continue;
    final by = 1 - nearer / long;
    v
      ..[i] = ex + x * by
      ..[i + 1] = ey + y * by
      ..[i + 2] = ez + z * by;
  }
}
