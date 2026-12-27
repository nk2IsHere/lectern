part of 'look_passes.dart';

/// The outline block's members (tt_outline.fmat), in order.
const _outlineParams = [
  'outline_on', 'sil_color', 'sil_invert', 'sil_params', 'cam_right', //
  'cam_up', 'cam_fwd', 'proj', 'lm', 'misc', 'fog_color', 'fog_params',
  'shadow', 'shadow_light', 'shadow_screen', 'shadow_color', 'color_plane',
  'uv_xform', 'uv_rot',
];

/// S1's toon outlines on the renderer (formats/telltale/visual/post.md
/// "Toon outline"), as the look draws them: a set's hull (the converter's
/// `outlineHull` primitive) through SceneToonOutline2 when `Render Color
/// Write` and `Render Toon Outline` hold and the set has bit 21; single-sided
/// hulls cull front faces, double-sided ones (0x10) nothing; a blended set's
/// hull draws with the translucent sets, under its set.
/// The least and the most metres by which a hull is behind its mesh with the
/// corrections of the original games. The most is about the depth of a limb,
/// which hides the hulls between the parts of a body.
const _hullLeast = 0.04, _hullMost = 0.3;

extension _TtOutlinePlan on LookPasses {
  /// The hull draw of [tt] (the hull's material) and its block: [vertex]
  /// gives its vertex stage for a block; [set] is its set's draw when the
  /// hull reads the set's diffuse alpha (ALPHA_TEST or VAR_ALPHA), whose
  /// texture and texture matrix it samples through.
  (DrawPlan, Float32List) _hullDraw({
    required String label,
    required String mesh,
    required TtMaterial tt,
    required AgentLook look,
    required _Prim prim,
    required StageResources Function(Uint8List params) vertex,
    required DrawPlan? set,
    required LookFrame frame,
    required double exposure,
    required Vector4 plane,
    required MirroredCamera camera,
  }) {
    final b = outlineBuffer(
      tt.outline,
      override: look.overrideToonOutlineColor,
      color: look.toonOutlineColor,
    );
    final f = camera.forward;
    final right = camera.up.cross(f)..normalize();
    final up = f.cross(right)..normalize();
    final p11 = 1 / libm.tan(camera.fovDegrees * math.pi / 240 / 2);
    Vector4 setMember(int i, Vector4 fallback) => switch (set) {
      final s? => Vector4.fromFloat32List(
        _blockBytes(
          s.pixelResources.blocks['MaterialParams']!,
        ).buffer.asFloat32List(i * 16, 4),
      ),
      null => fallback,
    };
    final values = {
      'outline_on': Vector4(
        1,
        tt.alphaTest ? 1 : 0,
        frame.slice.fixes ? _hullLeast : 0,
        frame.slice.fixes ? _hullMost : 0,
      ),
      'sil_color': b.silColor,
      'sil_invert': b.invertColor,
      'sil_params': Vector4(b.params.x, b.params.y, b.params.z * 0.05, 0),
      'cam_right': Vector4(right.x, right.y, right.z, 0),
      'cam_up': Vector4(up.x, up.y, up.z, 0),
      'cam_fwd': Vector4(f.x, f.y, f.z, 0),
      'proj': Vector4(p11 / (width / height), p11, camera.near, camera.far),
      'shadow': Vector4.zero(),
      'shadow_light': Vector4(0, 1, 0, 1),
      'shadow_screen': Vector4(0.015625, 0.027778, 1024, 0),
      'shadow_color': Vector4.zero(),
      'uv_xform': setMember(_params.indexOf('uv_xform'), Vector4(1, 1, 0, 0)),
      'uv_rot': setMember(_params.indexOf('uv_rot'), Vector4(1, 0, 0, 1)),
      ...ttMaterialParams(tt, look, frame.scene, exposure, plane),
    };
    final params = Float32List(_outlineParams.length * 4);
    for (final (i, k) in _outlineParams.indexed) {
      params.setAll(i * 4, values[k]!.storage);
    }
    final bytes = params.buffer.asUint8List();
    final skinned = prim.palette != null;
    final program = LookPrograms.outline(skinned);
    final twoSided = !tt.blend && tt.flags & 0x10 != 0;
    return (
      DrawPlan(
        label: label,
        vertex: program.vertex,
        pixel: program.pixel,
        geometry: DrawMeshGeometry(mesh, 0, 0, prim.indices),
        state: DrawState(
          cull: twoSided ? 'none' : 'front',
          frontCounterClockwise: true,
          depthWrite: !tt.blend,
          blends: [
            tt.blend
                ? const Blend(
                    enabled: true,
                    color: ['one', 'invSrcAlpha', 'add'],
                    alpha: ['one', 'invSrcAlpha', 'add'],
                  )
                : const Blend(),
          ],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        vertexResources: vertex(bytes),
        pixelResources: StageResources(
          blocks: {'MaterialParams': bytes},
          textures: {
            'diffuse_map':
                set?.pixelResources.textures['diffuse_map'] ??
                LookPasses._white,
            'tt_occlusion': LookPasses._black,
          },
          samplers: {
            0:
                set?.pixelResources.samplers[0] ??
                const SamplerState(
                  minLinear: false,
                  magLinear: false,
                  mipLinear: false,
                ),
            1: const SamplerState(),
          },
        ),
      ),
      params,
    );
  }
}
