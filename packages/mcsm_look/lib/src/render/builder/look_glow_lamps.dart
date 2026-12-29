part of 'look_passes.dart';

// The lamps of a relit scene that follow the game: the halo of puffs around a
// thing that the story makes glow, the beams with the colour that their agent
// gives them and the lights that ask for a lamp.

/// The halos closer than this are one lamp with the sum of their light, such as
/// the gems of an amulet.
const _haloApart = 0.8;

/// The greatest factor of a halo's strength.
const _haloMost = 1.5;

/// The lamps of the halos that the frame's particles draw.
final class _Halos {
  /// The lamps by their order in the frame, of which the first [count] shine.
  final lamps = KeptList<_Lamp>();
  int count = 0;

  /// The lamp of each particle texture in the look [surfaces], null for a
  /// texture that is no halo.
  final values = <String, LampValues?>{};
  Object? surfaces;

  /// The scratch of [sumPuffs].
  final sum = Float64List(7);

  /// The lamps of the lights that ask for one.
  final ofLights = Expando<_Lamp>();
}

extension _TtGlowLamps on LookPasses {
  /// Finds the halos of the frame among the particles [buckets].
  void _takeHalos(List<ParticleBucket> buckets) {
    final lit = _sunlit;
    if (lit == null) return;
    final h = lit.lamps.halos, surfaces = _sunlitState.surfaces!;
    h.count = 0;
    if (!identical(h.surfaces, surfaces)) {
      h
        ..surfaces = surfaces
        ..values.clear();
    }
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i], texture = b.texture;
      if (texture == null) continue;
      final v = h.values.containsKey(texture)
          ? h.values[texture]
          : h.values[texture] = _haloValues(surfaces, texture);
      if (v == null) continue;
      // alloc: a view of a halo's vertices
      final quads = Float32List.sublistView(b.vertices);
      if (sumPuffs(quads, b.count, h.sum)) _addHalo(h, v);
    }
  }

  // alloc-cold: once per texture of particles.
  static LampValues? _haloValues(SurfaceLook surfaces, String texture) {
    final v = surfaces.valuesOfTexture(texture.split('.').first)?.lamp;
    return v != null && v.glow && v.strength > 0 ? v : null;
  }

  /// Adds the puffs of [_Halos.sum] to the lamp beside them or gives them one
  /// of their own.
  void _addHalo(_Halos h, LampValues v) {
    final s = h.sum;
    for (var i = 0; i < h.count; i++) {
      final lamp = h.lamps[i], q = lamp.place;
      final x = q[0] - s[0], y = q[1] - s[1], z = q[2] - s[2];
      if (!identical(lamp.values, v) ||
          x * x + y * y + z * z > _haloApart * _haloApart) {
        continue;
      }
      for (var k = 0; k < 3; k++) {
        lamp.hue[k] += s[3 + k];
      }
      return;
    }
    if (h.count == h.lamps.length || !identical(h.lamps[h.count].values, v)) {
      _newHalo(h, v);
    }
    final lamp = h.lamps[h.count++];
    for (var k = 0; k < 3; k++) {
      lamp
        ..place[k] = s[k]
        ..hue[k] = s[3 + k];
    }
  }

  // alloc-cold: a frame with more halos than any before.
  static void _newHalo(_Halos h, LampValues v) {
    final lamp = _Lamp(v, Float32List(lampStride)..[7] = 1, 0)..placed = true;
    if (h.count == h.lamps.length) {
      h.lamps.add(lamp);
    } else {
      h.lamps[h.count] = lamp;
    }
  }

  /// Adds the lamps of the halos to those of the frame.
  void _addHalos(_Lamps l, LookFrame frame) {
    final h = l.halos;
    for (var i = 0; i < h.count; i++) {
      final lamp = h.lamps[i], hue = lamp.hue;
      final most = math.max(hue[0], math.max(hue[1], hue[2]));
      if (!(most > 0)) continue;
      for (var k = 0; k < 3; k++) {
        hue[k] /= most;
      }
      // alloc: a halo in the view
      final bright = math.sqrt(most);
      lamp
        ..glow = bright < _haloMost ? bright : _haloMost
        ..beside = _besideLight(lamp, frame.lights);
      l.all.add(lamp);
    }
  }

  /// Adds a lamp for each light that asks for one. The four lights of a mesh are
  /// light at its corners alone, and a large piece of ground has few of them.
  void _addLights(_Lamps l, List<TtLight> lights) {
    for (var i = 0; i < lights.length; i++) {
      final s = lights[i];
      if (!s.lamp || !s.on) continue;
      final glow = s.intensity * s.dimmer;
      if (!(glow > 0)) continue;
      var lamp = l.halos.ofLights[s];
      if (lamp == null || lamp.values.reach != s.maxDistance) {
        l.halos.ofLights[s] = lamp = _newLight(s);
      }
      final p = s.position, c = s.color;
      lamp.place
        ..[0] = p.x
        ..[1] = p.y
        ..[2] = p.z;
      lamp.hue
        ..[0] = c.x
        ..[1] = c.y
        ..[2] = c.z;
      lamp
        ..glow = glow
        // The light itself is on the characters.
        ..beside = true;
      l.all.add(lamp);
    }
  }

  // alloc-cold: once per light that asks for a lamp.
  static _Lamp _newLight(TtLight s) => _Lamp(
    LampValues(
      colour: const [1, 1, 1],
      strength: 2.5,
      reach: s.maxDistance,
      glow: true,
    ),
    Float32List(lampStride)..[7] = 1,
    0,
  )..placed = true;

  /// Whether the game has a light of its own for the glow of [lamp], which
  /// lights the characters around it already. One that reaches less lights the
  /// thing alone.
  static bool _besideLight(_Lamp lamp, List<TtLight> lights) {
    final p = lamp.place;
    for (var i = 0; i < lights.length; i++) {
      final s = lights[i];
      if (!s.on ||
          s.maxDistance < lamp.values.reach ||
          s.maxDistance > _lampPlacedReach) {
        continue;
      }
      final q = s.position;
      final x = p[0] - q.x, y = p[1] - q.y, z = p[2] - q.z;
      if (x * x + y * y + z * z < _lampPlaced * _lampPlaced) return true;
    }
    return false;
  }

  /// Gives [lamp] the colour and the opacity that [look] has for its texture
  /// now.
  void _followAgent(_Lamp lamp, AgentLook look) {
    lamp.glow =
        _share(look.vertexAlpha) *
        _share(look.textureInstance(lamp.texture).alpha);
    if (!identical(lamp.hueOf, look)) _newHue(lamp, look);
  }

  static double _share(double v) => v < 0
      ? 0
      : v > 1
      ? 1
      : v;

  /// Gives the beam [lamp] its score by the point of it that is nearest to the
  /// camera.
  void _rateBeam(_Lamps l, _Lamp lamp) {
    final v = lamp.values, reach = v.reach * l.wide, e = l.eye;
    if (lamp.twin || lamp.glow <= 0) return;
    if (!beamInView(l.planes, lamp.place, lamp.toward, reach)) return;
    lamp.rate(
      reach,
      beamWeight * v.strength * lamp.power * lamp.glow,
      beamDistance2(lamp.place, lamp.toward, e[0], e[1], e[2]),
    );
  }

  /// Writes the planes of the view into [out].
  void _viewPlanes(Float64List out) {
    final f = _frustum;
    _planeInto(out, 0, f.plane0);
    _planeInto(out, 4, f.plane1);
    _planeInto(out, 8, f.plane2);
    _planeInto(out, 12, f.plane3);
    _planeInto(out, 16, f.plane4);
    _planeInto(out, 20, f.plane5);
  }

  /// Writes [p] into [out] from [at] on. The camera's frame has z the other way
  /// round.
  static void _planeInto(Float64List out, int at, Plane p) => out
    ..[at] = p.normal.x
    ..[at + 1] = p.normal.y
    ..[at + 2] = -p.normal.z
    ..[at + 3] = p.constant;

  // alloc-cold: an agent whose colours changed.
  static void _newHue(_Lamp lamp, AgentLook look) {
    final c = look.textureDiffuse(lamp.texture), own = look.diffuseColor;
    lamp
      ..hueOf = look
      ..hue[0] = (c.x * own.x).clamp(0, 1).toDouble()
      ..hue[1] = (c.y * own.y).clamp(0, 1).toDouble()
      ..hue[2] = (c.z * own.z).clamp(0, 1).toDouble();
  }

  // alloc-cold: an agent whose sets changed.
  /// Makes one beam of the parts of [lamps] that stand over each other, with
  /// the colour of the longest part. The short ones are in the panes that give
  /// a beam its colour.
  static void _joinBeams(List<_Lamp> lamps) {
    for (var i = 0; i < lamps.length; i++) {
      if (!lamps[i].values.beam) continue;
      for (var k = lamps.length - 1; k > i; k--) {
        final a = lamps[i], b = lamps[k];
        if (!b.values.beam ||
            (a.at[0] - b.at[0]).abs() > _lampApart ||
            (a.at[2] - b.at[2]).abs() > _lampApart ||
            a.facing[1] <= 0 ||
            b.facing[1] <= 0) {
          continue;
        }
        final low = math.min(a.at[1], b.at[1]);
        final high = math.max(a.at[1] + a.facing[1], b.at[1] + b.facing[1]);
        final long = b.facing[1] > a.facing[1] ? b : a;
        lamps[i] = _Lamp(
          long.values,
          Float32List.fromList([
            ...[long.at[0], low, long.at[2]],
            ...[0, high - low, 0],
            ...[long.near, 1],
          ]),
          0,
          texture: long.texture,
          follows: true,
        );
        lamps.removeAt(k);
      }
    }
  }
}
