part of 'look_passes.dart';

/// The pass points of a build-time mod's look in the shown 3D scene's
/// display steps (frame_look.dart). The scene's colour holds display values.
extension _TtModLook on LookPasses {
  /// The passes of the look [slot] from the main pass's colour to the graded
  /// frame in [output]. They stand in the place of the resolve, the glow and
  /// FX_PostColor, whose vignette and brightness [post] gives to the look.
  List<PassPlan> _modLookPasses(
    LookSlot slot,
    List<_GlowSet> sets,
    Map<String, TargetSpec> targets,
    MirroredCamera camera,
    FrameSource source, {
    required DofParams? dof,
    required PostColor? post,
    required String output,
    required bool prepass,
  }) {
    final shownCamera = source.camera!;
    var glows = false, over = false;
    for (var i = 0; i < sets.length; i++) {
      final s = sets[i];
      if (s.glow > 0 || (s.emissive?.scale ?? 0) > 0) glows = true;
      if (s.over) over = true;
    }
    // alloc: the display steps are made each frame (kept draws after)
    final passes = <PassPlan>[
      if (!prepass && (over || dof != null))
        _linearDepth(sets, targets, camera, shownCamera.far),
    ];
    if (glows) {
      targets
        // alloc: as above
        ..[_n('glow_mask')] = TargetSpec(width, height, 'R8G8B8A8_UNORM')
        // alloc: as above
        ..[_n('glow_depth')] = TargetSpec(
          width,
          height,
          'D32_FLOAT_S8X24_UINT',
        );
      passes.add(_glowMask(sets, prepass, over));
      if (over) passes.add(_glowOver(sets, camera, targets));
    }
    final f = slot.inputs
      ..begin(
        _context,
        frame: _slots.frame,
        scene: shown,
        camera: shownCamera,
        step: source.step,
      )
      ..width = width
      ..height = height
      ..displayValues = true
      ..extendedRange = prefs.extendedRange
      ..[FrameInput.sceneColour] = _tex('hdr')
      ..[FrameInput.depth] = _tex(prepass ? 'depth' : 'scene_depth')
      ..[FrameInput.linearDepth] = targets.containsKey(_n('linear_depth'))
          ? _tex('linear_depth')
          : null
      ..[FrameInput.glowMask] = glows ? _tex('glow_mask') : null
      ..[FrameInput.glowOver] = over ? _tex('glow_over') : null;
    // The look adds its passes to the frame's list, which takes this scene's
    // passes in their order later.
    final frame = _context.passes, at = frame.length;
    slot.passes.beforePost(f);
    for (var i = at; i < frame.length; i++) {
      passes.add(frame[i]);
    }
    frame.length = at;
    if (dof != null) {
      // alloc: as above
      targets[_n('look_scene')] = TargetSpec(
        width,
        height,
        'R16G16B16A16_FLOAT',
      );
      passes.addAll(_dofPasses(dof, 'hdr', 'look_scene', targets));
      f[FrameInput.sceneColour] = _tex('look_scene');
    }
    if (post != null) {
      final tint = post.vignetteTint;
      if (post.vignette) {
        f.vignette
          ..[0] = tint.x
          ..[1] = tint.y
          ..[2] = tint.z
          ..[3] = tint.w
          ..[4] = post.vignetteStart
          ..[5] = post.vignetteRange
          ..[6] = post.vignetteFalloff;
      }
      f.gradingStops = _modGrey.stopsOf(
        post.framePost(carry: false),
        displayValues: true,
      );
      f.shadowCast.setAll(0, _modGrey.shadows);
      f.highlightCast.setAll(0, _modGrey.highlights);
    }
    final graded = _pass(
      'post_color',
      // alloc: as above
      [Attachment(_n(output))],
      null,
      const [],
    );
    slot.passes.grade(f, graded);
    return passes..add(graded);
  }
}

/// The brightness of the scene's grading, kept while its constants hold.
// alloc: once
final _modGrey = KeptGreyStops();
