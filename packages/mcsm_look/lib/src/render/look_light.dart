// The camera and the light of the shown 3D scene for the passes of a
// build-time mod's look (frame_look.dart).
import 'dart:typed_data';

import 'buffers/scene_buffers.dart' show tetrahedralColumns;

/// The camera of a frame. The axes have unit length and a point at the view
/// depth z is at [position] + z · ([forward] + x · [tanX] · [right] + y ·
/// [tanY] · [up]) with x and y from -1 to 1.
final class LookCamera {
  final position = Float64List(3);
  final right = Float64List(3), up = Float64List(3), forward = Float64List(3);
  double tanX = 1, tanY = 1, near = 0.1, far = 1000;

  /// Takes the row-vector view matrix [view] and projection [projection] of
  /// 16 floats each.
  void set(
    Float64List view,
    Float64List projection,
    List<double> position, {
    required double near,
    required double far,
  }) {
    for (var i = 0; i < 3; i++) {
      right[i] = view[i * 4];
      up[i] = view[i * 4 + 1];
      forward[i] = -view[i * 4 + 2];
      this.position[i] = position[i];
    }
    tanX = 1 / projection[0];
    tanY = 1 / projection[5];
    this.near = near;
    this.far = far;
  }
}

/// The light of a frame in linear light. A colour gives the brightness of a
/// white surface that faces the light, before the camera's exposure. The
/// shadow maps, the cascades and the light grid are textures by role
/// (FrameInput).
final class LookLight {
  /// The key light with shadow cascades, which is the sun or the moon, and
  /// the direction towards it. [cascades] is 0 without such a light.
  final keyColour = Float64List(3), keyDirection = Float64List(3);
  int cascades = 0;

  /// The rows of the sun's own maps ([FrameInput.sunNear]) in a scene that the
  /// look lights anew, or null. Three rows take a place to its texel and its
  /// depth in the near map, three to those in the far one. The last row has
  /// the texels across a map and the size of a texel of each.
  Float32List? sunMaps;

  /// The glowing blocks of such a scene with the tiles of the screen that they
  /// reach, the block `Lamps` of `bodies/sunlit_lamps.glsl`, or null.
  Uint8List? lamps;

  /// The direction from the camera to the disc of the sun or the moon in the
  /// sky, or zeros for a scene that shows none.
  final disc = Float64List(3);

  /// The layer of cascade c in the shadow maps in the bits from 6 · c on.
  int cascadeLayers = 0;

  /// The moment shadow maps' bias towards a half, their depth bias and their
  /// light bleeding reduction.
  final shadowBias = Float64List(3);

  /// The scene's own fog, which the main pass applies already. The density
  /// is the one at the camera's height, per metre and in powers of 2. All
  /// are 0 without fog.
  final fogColour = Float64List(3);
  double fogDensity = 0, fogStart = 0, fogOpacity = 0;

  /// The mean of the ambient light.
  final ambient = Float64List(3);

  /// The colour that the scene tints its frame with and the share of it.
  final tint = Float64List(4);

  /// The scene's local lights in the layout of BufferLightEnvData_High
  /// (shaders/effects/bodies/buffer_light_env_data_high.glsl), or null
  /// without a light grid. The bits of [mask] choose the lights of the set.
  Uint8List? list;
  final mask = Uint32List(4);

  /// The columns u, v and w of the four faces of a point light's shadow.
  Float32List get faces => tetrahedralColumns;

  /// Removes every light.
  void clear() {
    list = null;
    sunMaps = null;
    lamps = null;
    cascades = cascadeLayers = 0;
    fogDensity = fogStart = fogOpacity = 0;
    for (var i = 0; i < 3; i++) {
      keyColour[i] = keyDirection[i] = shadowBias[i] = disc[i] = 0;
      fogColour[i] = ambient[i] = 0;
    }
    for (var i = 0; i < 4; i++) {
      tint[i] = 0;
      mask[i] = 0;
    }
  }
}
