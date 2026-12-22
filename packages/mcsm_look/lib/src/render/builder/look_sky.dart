part of 'look_passes.dart';

// The sky of a build-time mod's look in the shown scene
// (mesh/mesh_sky_display.frag).

/// A scratch of a place and a direction.
final _skyEye = Float64List(3), _skyTo = Float64List(3);

/// The float of MaterialParams that holds the [SkyPart] of a set, which the
/// shipped programs leave out.
final _skyPartAt = _paramAt['fog_params']! * 4 + 2;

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
    if (!shown) {
      final t = lit?.toward;
      _skyTo
        ..[0] = t?.x ?? 0
        ..[1] = t?.y ?? 0
        ..[2] = t?.z ?? 0;
    }
    sky.aim(_skyTo[0], _skyTo[1], _skyTo[2], shown: shown, fades: lit == null);
    final bytes = _slots.roleCopy(SkyPaint.role, sky.bytes);
    giveRole(_frameBlocks, SkyPaint.role, bytes);
    return sky;
  }

  /// The part of the look's sky that a set with the base texture [diffuse] and
  /// the blend [kind] draws in the view being built.
  SkyPart _skyPartOf(TextureRef diffuse, DrawBlend kind) {
    final sky = _sky;
    if (sky == null || diffuse is! FileTexture) return SkyPart.none;
    final part = _sunlitState.surfaces!.valuesOfTexture(diffuse.stem)?.sky;
    if (part == null || !sky.paints(part)) return SkyPart.none;
    return switch (part) {
          // A layer over a dome that keeps a share of its own colours has a part in
          // these.
          SkyPart.dome => kind == DrawBlend.opaque || sky.covers,
          SkyPart.clouds ||
          SkyPart.disc => kind == DrawBlend.opaque || kind == DrawBlend.blend,
          // The stars' texels are sharp already.
          _ => false,
        }
        ? part
        : SkyPart.none;
  }
}
