part of 'look_passes.dart';

/// The pass points of a build-time mod's look in the shown 3D scene's
/// display steps (frame_look.dart). The scene's colour holds display values.
extension _TtModLook on LookPasses {
  /// The passes of the look [slot] from the main pass's colour to the scene
  /// with the look in [output]. They stand in the place of the resolve and
  /// the glow. The grading [post] follows them.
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
      ..displayOutput = true
      ..[FrameInput.sceneColour] = _tex('hdr')
      ..[FrameInput.depth] = _tex(prepass ? 'depth' : 'scene_depth')
      ..[FrameInput.linearDepth] = targets.containsKey(_n('linear_depth'))
          ? _tex('linear_depth')
          : null
      ..[FrameInput.glowMask] = glows ? _tex('glow_mask') : null
      ..[FrameInput.glowOver] = over ? _tex('glow_over') : null;
    if (post != null) {
      f.gradingStops = _modGrey.stopsOf(
        post.framePost(carry: false),
        displayValues: true,
      );
    }
    f
      ..view.take(shownCamera, width / height)
      ..folder = slice
      ..source = source;
    // The look adds its passes to the frame's list, which takes this scene's
    // passes in their order later.
    final frame = _context.passes, at = frame.length;
    slot.passes.beforeOpaque(f);
    f.light.sky = _sky;
    final lit = _sunlit;
    if (lit != null || (_sky?.hazes ?? false)) {
      _linearInputs(f, camera, prepass);
      if (lit != null) _sunlitInputs(lit, f);
      slot.passes.afterOpaque(f);
    }
    slot.passes.beforePost(f);
    for (var i = at; i < frame.length; i++) {
      passes.add(frame[i]);
    }
    frame.length = at;
    final composed = _pass(
      'look_scene',
      // alloc: as above
      [Attachment(_n(output))],
      null,
      const [],
    );
    slot.passes.compose(f, composed);
    return passes..add(composed);
  }
}

// alloc: the display steps are made each frame
/// The `FramePost` block of [post] with the look's grading [grade].
Uint8List _gradingOf(
  PostColor post,
  LookGrade? grade, {
  required bool carry,
  required bool extended,
}) {
  if (grade == null && extended) return post.framePostExtended();
  final block = post.framePost(carry: carry || extended).buffer.asUint8List();
  grade?.write(block, displayValues: true);
  return extended ? extendedFramePost(block) : block;
}

/// The brightness of the scene's grading, kept while its constants hold.
// alloc: once
final _modGrey = KeptGreyStops();
