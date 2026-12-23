// The glow that the game gives a material, for the lamps of a build-time mod's
// look that shine only while the story makes a thing glow (block_lights.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import '../frame_source.dart' show SceneAgent;
import '../materials/look_material.dart';

/// The factors of the light that a material emits, which agents animate.
const _strength = 'emissiveIntensity', _colour = 'emissiveColor';

/// The greatest factor of a lamp's strength. A flash of the story goes far
/// beyond it.
const _most = 2.0;

/// The light that the material of one agent's draw emits in the current frame.
final class LampGlow {
  // alloc-cold: once per lamp of a scene that glows with its material.
  LampGlow(LookMaterial look)
    : _strengthKey = look.runtimeOf(_strength),
      _colourKey = look.runtimeOf(_colour),
      _strengthOwn = switch (look.parameters[_strength]) {
        final num v => v.toDouble(),
        // A material without the factors never glows by the story.
        _ => 0,
      },
      _colourOwn = _colourOf(look.parameters[_colour], linear: true);

  final String? _strengthKey, _colourKey;
  final double _strengthOwn;
  final Float64List? _colourOwn;

  /// The factor of the lamp's strength, 0 while the material does not glow.
  double level = 0;

  /// The hue of the glow as the eye sees it, its greatest part 1.
  final hue = Float64List(3)..fillRange(0, 3, 1);

  int? _version;
  Object? _set;

  /// Reads the glow of [a]. The values hold while its keys do.
  void read(SceneAgent a) {
    final v = a.keysVersion;
    if (v != null && v == _version && identical(a.keysSet, _set)) return;
    _version = v;
    _set = a.keysSet;
    _readKeys(a);
  }

  // alloc-cold: an agent whose keys changed.
  void _readKeys(SceneAgent a) {
    final strength = switch (_strengthKey) {
      final k? => switch (a.keys(k)) {
        final num v => v.toDouble(),
        _ => _strengthOwn,
      },
      _ => _strengthOwn,
    };
    final c = switch (_colourKey) {
      final k? => _colourOf(a.keys(k), linear: false) ?? _colourOwn,
      _ => _colourOwn,
    };
    var most = 1.0;
    if (c == null) {
      hue.fillRange(0, 3, 1);
    } else {
      most = math.max(c[0], math.max(c[1], c[2]));
      for (var k = 0; k < 3; k++) {
        hue[k] = most > 0 ? c[k] / most : 0;
      }
    }
    level = strength > 0 && most > 0 ? math.min(strength * most, _most) : 0;
  }

  /// The colour [v] of a key, or null for another value. The values of a
  /// material itself are [linear] light.
  static Float64List? _colourOf(Object? v, {required bool linear}) {
    if (v is! List || v.length < 3) return null;
    final out = Float64List(3);
    for (var k = 0; k < 3; k++) {
      final x = v[k];
      if (x is! num) return null;
      final c = math.max(x.toDouble(), 0.0);
      out[k] = linear ? math.pow(c, 1 / 2.2).toDouble() : c;
    }
    return out;
  }
}

/// Moves the point [at] of the bind pose of a mesh with the joints [bones] to
/// its place in [a]'s root space as posed now, the mean of the joints' moves.
/// Writes it into [out]. Without a pose the point stays.
void posedPoint(
  SceneAgent a,
  List<String> bones,
  Float32List at,
  Float32List out,
) {
  out.setRange(0, 3, at);
  Float32List? rows;
  Int32List? places;
  if (a.skinTable case final t?) {
    places = t.posePalette(bones);
    if (places == null) return;
    rows = t.rows;
  } else {
    rows = a.bones?.call(bones);
  }
  if (rows == null) return;
  final x = at[0], y = at[1], z = at[2];
  var px = 0.0, py = 0.0, pz = 0.0;
  var n = 0;
  for (var i = 0; i < bones.length; i++) {
    final o = (places == null ? i : places[i]) * 12;
    if (o < 0 || o + 12 > rows.length) continue;
    px += rows[o] * x + rows[o + 1] * y + rows[o + 2] * z + rows[o + 3];
    py += rows[o + 4] * x + rows[o + 5] * y + rows[o + 6] * z + rows[o + 7];
    pz += rows[o + 8] * x + rows[o + 9] * y + rows[o + 10] * z + rows[o + 11];
    n++;
  }
  if (n == 0) return;
  out
    ..[0] = px / n
    ..[1] = py / n
    ..[2] = pz / n;
}
