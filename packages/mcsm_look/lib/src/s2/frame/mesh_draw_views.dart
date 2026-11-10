part of 'mesh_draws.dart';

/// [s] through the agent's world matrix (Matrix4 storage, the exe's
/// row-vector layout), its radius by the largest axis scale.
S2Sphere _worldSphere(S2Sphere s, Float32List w) {
  double axis(int r) => math.sqrt(
    w[r * 4] * w[r * 4] +
        w[r * 4 + 1] * w[r * 4 + 1] +
        w[r * 4 + 2] * w[r * 4 + 2],
  );
  final scale = math.max(axis(0), math.max(axis(1), axis(2)));
  return (
    x: s.x * w[0] + s.y * w[4] + s.z * w[8] + w[12],
    y: s.x * w[1] + s.y * w[5] + s.z * w[9] + w[13],
    z: s.x * w[2] + s.y * w[6] + s.z * w[10] + w[14],
    r: s.r * scale,
  );
}

/// Whether [d] reaches inside a view's six [planes] (s2FrustumPlanes): its
/// mesh's box, through the agent's world matrix, has a corner inside each
/// plane, and its batch's sphere reaches inside them all. The box test
/// drops whole agents the batch spheres keep (the treasure room's lamps,
/// skull, far wall, flowers and the clouds overhead).
/// [ORACLE2 ep201 Treasure Room Intro] [INF]
bool s2MeshDrawInView(S2MeshDraw d, List<double> planes) =>
    s2BoxInView(d.meshBox, d.agent.world, planes) &&
    s2SphereInFrustum(planes, [d.sphere.x, d.sphere.y, d.sphere.z], d.sphere.r);

/// Whether a box (min, max in its own space) under world matrix [w]
/// (Matrix4 storage) has, for every one of the six [planes], a corner on
/// the plane's inner side.
bool s2BoxInView(List<double> box, Float32List w, List<double> planes) {
  final c = _corners;
  for (var k = 0; k < 8; k++) {
    final x = box[k & 1 != 0 ? 3 : 0];
    final y = box[k & 2 != 0 ? 4 : 1];
    final z = box[k & 4 != 0 ? 5 : 2];
    c[k * 3] = x * w[0] + y * w[4] + z * w[8] + w[12];
    c[k * 3 + 1] = x * w[1] + y * w[5] + z * w[9] + w[13];
    c[k * 3 + 2] = x * w[2] + y * w[6] + z * w[10] + w[14];
  }
  for (var p = 0; p < 24; p += 4) {
    var inside = false;
    for (var k = 0; k < 24 && !inside; k += 3) {
      inside =
          c[k] * planes[p] +
              c[k + 1] * planes[p + 1] +
              c[k + 2] * planes[p + 2] +
              planes[p + 3] >=
          0;
    }
    if (!inside) return false;
  }
  return true;
}

/// [s2BoxInView]'s corners, reused: it runs for every draw in every view.
final _corners = Float64List(24);
