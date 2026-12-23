part of 'look_passes.dart';

/// S1's depth of field (formats/telltale/visual/post.md "Depth of field").
extension _TtDofPlan on LookPasses {
  /// S1's DOF chain (post passes 39, 41, 42/43, 46/47) and FX_PostColor's
  /// DOF composite, all RGBA8 at the render quality's sizes (level 0). With the
  /// `FramePost` block [grading] the composite's draw grades the frame too.
  List<PassPlan> _dofPasses(
    DofParams p,
    String input,
    String output,
    Map<String, TargetSpec> targets, {
    Uint8List? grading,
  }) {
    const q = 0;
    final w = width, h = height;
    int at(double v) => v < 1 ? 1 : v.toInt();
    final bw = DofParams.blurWidthsAt(q), bh = DofParams.blurHeightsAt(q);
    final f2 = DofParams.far2At(q);
    targets
      ..[_n('dof_full')] = TargetSpec(w, h, 'R8G8B8A8_UNORM')
      ..[_n('dof_half')] = TargetSpec(at(w / 2), at(h / 2), 'R8G8B8A8_UNORM');
    for (final (n, fw, fh) in [
      ('dof_near_h', bw.nearH, bh.nearH),
      ('dof_far_h', bw.farH, bh.farH),
      ('dof_near_v', bw.nearV, bh.nearV),
      ('dof_far_v', bw.farV, bh.farV),
      ('dof_far_h2', f2.hw, f2.hh),
      ('dof_far_v2', f2.vw, f2.vh),
    ]) {
      targets[_n(n)] = TargetSpec(
        at((w * fw).toInt().toDouble()),
        at((h * fh).toInt().toDouble()),
        'R8G8B8A8_UNORM',
      );
    }
    TargetSpec t(String n) => targets[_n(n)]!;
    final info = p.uniforms().buffer.asUint8List();
    Uint8List blur(double sx, double sy, int mode, int radius, List<double> w) {
      double at(int i) => i < w.length ? w[i] : 0;
      return Float32List.fromList([
        sx, sy, 0, 0, //
        mode.toDouble(), radius.toDouble(), 0, 0, //
        at(0), at(1), at(2), at(3), //
        at(4), at(5), 0, 0,
      ]).buffer.asUint8List();
    }

    RenderPassPlan step(
      String target,
      String pixel,
      Map<String, TextureRef> textures,
      Map<String, Uint8List> blocks, {
      Set<String> point = const {},
    }) => _pass(
      target,
      [Attachment(_n(target))],
      null,
      [
        _fullscreen(
          target,
          pixel,
          t(target),
          StageResources(
            blocks: blocks,
            textures: textures,
            samplers: {
              for (final (i, n) in textures.keys.indexed)
                i: point.contains(n)
                    ? _TtPostPlan._pointClamp
                    : _TtPostPlan._linearClamp,
            },
          ),
        ),
      ],
    );
    final near = dofGaussianWeights(5);
    final rf = DofParams.resolutionFractionAt(q);
    final hx = rf / t('dof_near_h').width, vy = rf / t('dof_near_v').height;
    const blurShader = LookPrograms.dofBlur;
    final passes = [
      // Pass 39: colour + coc at full size (depth read at the pixel),
      // through our prepare program.
      _pass(
        'dof_full',
        // alloc: S1's post passes are made each frame (kept draws after)
        [
          // alloc: as above
          Attachment(_n('dof_full')),
        ],
        null,
        // alloc: as above
        [
          fullScreenDraw(
            label: 'dof_full',
            pixel: dofPrepareProgram,
            // alloc: as above
            blocks: {'FrameDofPrepare': p.framePrepare().buffer.asUint8List()},
            textures: {
              'source': _tex(input),
              'linearDepth': _tex('linear_depth'),
              'layerDepth': _tex('linear_depth'),
            },
            samplers: const {
              0: _TtPostPlan._linearClamp,
              1: _TtPostPlan._pointClamp,
              2: _TtPostPlan._pointClamp,
            },
            width: t('dof_full').width,
            height: t('dof_full').height,
          ),
        ],
      ),
      // Pass 41: half size.
      step('dof_half', LookPrograms.dofHalf, {
        'source_image': _tex('dof_full'),
      }, const {}),
      // Passes 42/43: steps are the target's texel × the resolution
      // fraction.
      step(
        'dof_near_h',
        blurShader,
        {'source_image': _tex('dof_half')},
        {'DofInfo': info, 'DofBlurInfo': blur(hx, 0, 0, 5, near)},
      ),
      step(
        'dof_far_h',
        blurShader,
        {'source_image': _tex('dof_half')},
        {'DofInfo': info, 'DofBlurInfo': blur(hx, 0, 1, 5, near)},
      ),
      step(
        'dof_near_v',
        blurShader,
        {'source_image': _tex('dof_near_h')},
        {'DofInfo': info, 'DofBlurInfo': blur(0, vy, 2, 5, near)},
      ),
      step(
        'dof_far_v',
        blurShader,
        {'source_image': _tex('dof_far_h')},
        {'DofInfo': info, 'DofBlurInfo': blur(0, vy, 1, 5, near)},
      ),
    ];
    // Passes 46/47 (DOF_FAR_BLUR_4x): only when Max - Far > 0.5; the
    // composite weighs them by 0 otherwise.
    var farV2 = 'dof_far_v';
    if (p.farTwice) {
      final ff = DofParams.farResolutionFractionAt(q);
      final r = DofParams.farBlurRadiusAt(q);
      final far = dofGaussianWeights(r);
      passes
        ..add(
          step(
            'dof_far_h2',
            blurShader,
            {'source_image': _tex('dof_far_v')},
            {
              'DofInfo': info,
              'DofBlurInfo': blur(ff / t('dof_far_h2').width, 0, 1, r, far),
            },
          ),
        )
        ..add(
          step(
            'dof_far_v2',
            blurShader,
            {'source_image': _tex('dof_far_h2')},
            {
              'DofInfo': info,
              'DofBlurInfo': blur(0, ff / t('dof_far_v2').height, 1, r, far),
            },
          ),
        );
      farV2 = 'dof_far_v2';
    }
    targets[_n(output)] ??= TargetSpec(w, h, 'R8G8B8A8_UNORM');
    if (grading != null) {
      PostColor.compositeDof(grading, p);
      final draw = postColorDraw(
        label: 'post_color',
        source: _tex(input),
        sampler: _TtPostPlan._linearClamp,
        post: grading,
        width: w,
        height: h,
        dofStored: _tex('dof_full'),
        dofFar: _tex('dof_far_v'),
        dofNear: _tex('dof_near_v'),
        radialInput: _tex(farV2),
      );
      // alloc: S1's post passes are made each frame (kept draws after)
      final into = [
        // alloc: as above
        Attachment(_n(output)),
      ];
      // alloc: as above
      return passes..add(_pass('post_color', into, null, [draw]));
    }
    passes.add(
      _pass(
        'dof_composite',
        [Attachment(_n(output))],
        null,
        [
          _fullscreen(
            'dof_composite',
            LookPrograms.dofComposite,
            t(output),
            StageResources(
              blocks: {'DofInfo': info},
              textures: {
                'input_color': _tex(input),
                'dof_full': _tex('dof_full'),
                'near_v': _tex('dof_near_v'),
                'far_v1': _tex('dof_far_v'),
                'far_v2': _tex(farV2),
              },
              samplers: {
                for (var i = 0; i < 5; i++) i: _TtPostPlan._linearClamp,
              },
            ),
          ),
        ],
      ),
    );
    return passes;
  }
}
