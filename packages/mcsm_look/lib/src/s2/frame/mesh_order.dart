import 'frame_builder.dart';
import 'mesh_draws.dart';

/// The G-buffer's draw order of the opaque batches. The exe sorts each
/// render list by a 64-bit key (ascending, std::sort) whose fields are not
/// traced yet; until then the batches keep agent, mesh and batch order.
/// [EXE2 0x14052ab80, 0x14052b0c0]
List<S2MeshDraw> s2SortOpaque(S2Frame f, List<S2MeshDraw> draws) => draws;

/// The main pass's draw order of the opaque batches (see [s2SortOpaque]).
List<S2MeshDraw> s2SortMain(S2Frame f, List<S2MeshDraw> draws) => draws;

/// The main pass's translucent batches, back to front by their spheres'
/// distance from the camera until the exe's key is traced.
List<S2MeshDraw> s2SortTranslucent(S2Frame f, List<S2MeshDraw> draws) {
  final c = f.cameraState.position;
  double d2(S2MeshDraw d) {
    final x = d.sphere.x - c[0], y = d.sphere.y - c[1], z = d.sphere.z - c[2];
    return x * x + y * y + z * z;
  }

  return [...draws]..sort((a, b) => d2(b).compareTo(d2(a)));
}
