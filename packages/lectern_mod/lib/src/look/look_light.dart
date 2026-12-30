import 'dart:typed_data';

import 'look_layout.dart';

/// The camera of the shown scene.
final class LookCamera {
  final position = Float64List(3);
  final right = Float64List(3), up = Float64List(3), forward = Float64List(3);

  /// The tangents of half the angles of the view, and its two planes.
  double tanX = 1, tanY = 1, near = 0.1, far = 1000;

  void _take(Float64List from) {
    for (var i = 0; i < 3; i++) {
      position[i] = from[LookFacts.position + i];
      right[i] = from[LookFacts.right + i];
      up[i] = from[LookFacts.up + i];
      forward[i] = from[LookFacts.forward + i];
    }
    tanX = from[LookFacts.lens];
    tanY = from[LookFacts.lens + 1];
    near = from[LookFacts.lens + 2];
    far = from[LookFacts.lens + 3];
  }
}

/// The kinds of the lamps in [LookLight.sources].
abstract final class LookLamp {
  static const point = 0, spot = 1, sun = 2;
}

/// The sky of the look in this frame.
final class LookSky {
  /// The rows of the block `LookSky`.
  final values = Float64List(LookFacts.skyRows);

  /// The brightness of the scene's light on its own dome in this frame as a
  /// factor of the one for which the sky was made.
  double light = 1;

  /// Whether nothing of the shipped sky is left, and whether things far away
  /// take its colour.
  bool covers = false, hazes = false;
}

/// The light of a frame in linear light. A colour gives the brightness of a
/// white surface that faces the light, before the camera's exposure.
final class LookLight {
  /// The key light with shadow cascades and the direction towards it.
  /// [cascades] is 0 without such a light.
  final keyColour = Float64List(3), keyDirection = Float64List(3);
  int cascades = 0;

  /// The layer of cascade c in the shadow maps in the bits from 6 · c on.
  int cascadeLayers = 0;

  /// Blocks for the passes that Lectern fills: the scene's local lights, the
  /// glowing blocks of a scene with display values and the rows of the sun's
  /// maps there. Each is null in a scene without it.
  Uint8List? list, lamps, sunMaps;

  /// The bits of [mask] choose the lights of [list].
  final mask = Uint32List(4);

  /// The direction from the camera to the disc of the sun or the moon, or
  /// zeros.
  final disc = Float64List(3);

  /// The sky of the look, or null in a scene that keeps the shipped one.
  LookSky? sky;
  final _sky = LookSky();

  /// The moment shadow maps' bias towards a half, their depth bias and their
  /// light bleeding reduction.
  final shadowBias = Float64List(3);

  /// The scene's own fog, all 0 without one.
  final fogColour = Float64List(3);
  double fogDensity = 0, fogStart = 0, fogOpacity = 0;

  /// The mean of the ambient light, and the colour that the scene tints its
  /// frame with and the share of it.
  final ambient = Float64List(3), tint = Float64List(4);

  /// The sun and the lamps that are on, [lampFloats] numbers each: the place
  /// and the radius, the colour and the power of the falloff, the direction
  /// and the [LookLamp] kind, then the scale and the offset of the cosine of a
  /// spot light's angle, 1 for a lamp of the lightmaps and an unused number.
  final sources = Float64List(mostLamps * lampFloats);
  int lampCount = 0;
  static const mostLamps = LookFacts.mostLamps;
  static const lampFloats = LookFacts.lampNumbers;

  /// The columns u, v and w of the four faces of a point light's shadow.
  Float32List faces = Float32List(0);

  // Handles that only their identity tells apart.
  static final _list = Uint8List(0);
  static final _lamps = Uint8List(0);
  static final _sunMaps = Uint8List(0);

  /// The number of a block that Lectern made, or null for another one.
  static int? numberOf(Uint8List block) => identical(block, _list)
      ? lightListBlock
      : identical(block, _lamps)
      ? lampsBlock
      : identical(block, _sunMaps)
      ? sunMapsBlock
      : null;

  void _take(Float64List from, Int64List words, int flags) {
    for (var i = 0; i < 3; i++) {
      keyColour[i] = from[LookFacts.keyColour + i];
      keyDirection[i] = from[LookFacts.keyDirection + i];
      shadowBias[i] = from[LookFacts.shadowBias + i];
      disc[i] = from[LookFacts.disc + i];
      fogColour[i] = from[LookFacts.fogColour + i];
      ambient[i] = from[LookFacts.ambient + i];
    }
    for (var i = 0; i < 4; i++) {
      tint[i] = from[LookFacts.tint + i];
      mask[i] = words[LookFacts.mask + i];
    }
    cascades = words[LookFacts.cascades];
    cascadeLayers = words[LookFacts.cascadeLayers];
    fogDensity = from[LookFacts.fogDensity];
    fogStart = from[LookFacts.fogStart];
    fogOpacity = from[LookFacts.fogOpacity];
    list = flags & LookFacts.hasLightList == 0 ? null : _list;
    lamps = flags & LookFacts.hasLamps == 0 ? null : _lamps;
    sunMaps = flags & LookFacts.hasSunMaps == 0 ? null : _sunMaps;
    if (flags & LookFacts.hasSky == 0) {
      sky = null;
    } else {
      final s = sky = _sky;
      for (var i = 0; i < LookFacts.skyRows; i++) {
        s.values[i] = from[LookFacts.sky + i];
      }
      s
        ..light = from[LookFacts.skyLight]
        ..covers = flags & LookFacts.skyCovers != 0
        ..hazes = flags & LookFacts.skyHazes != 0;
    }
    lampCount = words[LookFacts.lampCount];
    for (var i = 0, n = lampCount * lampFloats; i < n; i++) {
      sources[i] = from[LookFacts.lamps + i];
    }
  }
}

/// Takes the facts of a frame into [camera] and [light].
void takeLookFacts(
  LookCamera camera,
  LookLight light,
  Float64List from,
  Int64List words,
) {
  camera._take(from);
  light._take(from, words, words[LookFacts.flags]);
}
