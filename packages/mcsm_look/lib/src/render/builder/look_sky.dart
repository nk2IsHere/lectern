part of 'look_passes.dart';

// The sky of a build-time mod's look in the shown scene
// (mesh/mesh_sky_display.frag).

/// A scratch of a place and a direction.
final _skyEye = Float64List(3), _skyTo = Float64List(3);

/// The float of MaterialParams that holds the [SkyPart] of a set, which the
/// shipped programs leave out.
final _skyPartAt = _paramAt['fog_params']! * 4 + 2;

/// The floats of MaterialParams with the light from all sides, that of the four
/// lamps by channel and the factor of the base texture, and the display value
/// [v] in linear light.
final _ambientAt = _paramAt['ambient_color']! * 4;
final _lampAt = _paramAt['light_r']! * 4;
final _shAt = _paramAt['sh0']! * 4, _diffuseAt = _paramAt['diffuse_color']! * 4;
// alloc: the argument of dart:math's functions is a num
double _displayLight(double v) => v <= 0 ? 0 : libm.pow(v, 2.2);

/// The floats of MaterialParams with the colour of the scene's own fog.
final _fogAt = _paramAt['fog_color']! * 4;

extension _TtSky on LookPasses {
  /// The look's sky for the shown scene with the disc of this frame, or null
  /// for a scene that keeps its own. [lit] is the look's light on the scene.
  SkyPaint? _takeSky(FrameSource source, CameraState camera, _Sunlit? lit) {
    final sky = _sunlitState.sky;
    if (sky == null) return null;
    _skyEye.setAll(0, camera.position);
    final shown = skyDisc(source, _skyEye, _skyTo);
    // The disc of a sun that the look has placed stands there.
    final placed = shown && lit?.light.toward != null;
    if (!shown || placed) {
      final t = lit?.toward;
      _skyTo
        ..[0] = t?.x ?? 0
        ..[1] = t?.y ?? 0
        ..[2] = t?.z ?? 0;
    }
    // Its values are those of the last frame, as the agents of this one are not
    // lit yet.
    if (_domeParams.isNotEmpty) {
      sky.takeLight(
        _domeLight(0),
        _domeLight(1),
        _domeLight(2),
        step: source.step,
      );
      if (sky.lightless != _skyLeft) {
        // The programs of the sky's draws change.
        _skyLeft = sky.lightless;
        _agentMemos.clear();
        _constants.clear();
      }
      if (_skyLeft) return null;
    }
    sky.aim(_skyTo[0], _skyTo[1], _skyTo[2], shown: shown, placed: placed);
    if (sky.hidesDisc != _discGone) {
      // The scene's own disc comes or goes.
      _discGone = sky.hidesDisc;
      _agentMemos.clear();
      _constants.clear();
    }
    final bytes = _slots.roleCopy(SkyPaint.role, sky.bytes);
    giveRole(_frameBlocks, SkyPaint.role, bytes);
    return sky;
  }

  /// The channel [i] of the light on the sets of the dome. A dome has a set
  /// behind and layers over it, whose light adds up. It comes from all sides or
  /// from lamps, of which one with a place reaches about a half of the dome.
  double _domeLight(int i) {
    var sum = 0.0;
    for (var k = 0; k < _domeParams.length; k++) {
      final p = _domeParams[k], lamps = _lampAt + i * 4;
      final lit =
          p[_shAt + i] +
          p[_ambientAt + i] +
          0.5 * (p[lamps] + p[lamps + 1] + p[lamps + 2] + p[lamps + 3]);
      sum += _displayLight(lit * p[_diffuseAt + i] * p[_opacityAt]);
    }
    return sum;
  }

  /// Notes the values [params] of a set of the dome.
  void _noteDome(Float32List params) {
    for (var k = 0; k < _domeParams.length; k++) {
      if (identical(_domeParams[k], params)) return;
    }
    // alloc: once per set of a dome
    _domeParams.add(params);
  }

  /// The part of the sky that the base texture [texture] stands for on the mesh
  /// [mesh]. A dome's mesh has sets with the textures of blocks too, which the
  /// table lists as `<mesh>/<texture>`.
  SkyPart _skyPart(String texture, String mesh) {
    final surfaces = _sunlitState.surfaces!;
    final own = surfaces.valuesOfTexture(texture)?.sky ?? SkyPart.none;
    if (own != SkyPart.none || !mesh.startsWith('obj_skydome')) return own;
    // alloc: once per set of a dome made anew
    return surfaces.valuesOfTexture('$mesh/$texture')?.sky ?? SkyPart.none;
  }

  /// The part of the look's sky that a set with the base texture [diffuse] and
  /// the blend [kind] draws in the view being built.
  SkyPart _skyPartOf(TextureRef diffuse, DrawBlend kind, String mesh) {
    final sky = _sky;
    if (sky == null || diffuse is! FileTexture) return SkyPart.none;
    final part = _skyPart(diffuse.stem, mesh);
    if (part == SkyPart.none || !sky.paints(part)) return SkyPart.none;
    return switch (part) {
          // A layer over a dome that keeps a share of its own colours has a part in
          // these.
          SkyPart.dome => kind == DrawBlend.opaque || sky.covers,
          SkyPart.clouds ||
          SkyPart.disc => kind == DrawBlend.opaque || kind == DrawBlend.blend,
          SkyPart.halo => true,
          // The stars' texels are sharp already.
          _ => false,
        }
        ? part
        : SkyPart.none;
  }
}
