part of 'look_passes.dart';

/// One set of the frame as S1's glow mask draws it: the main pass's draw,
/// whether it is on the opaque path, its glow g (the material's or its
/// texture instance's Glow Intensity × the agent's vertex alpha × the
/// instance's alpha; 0 off the glow draws) and, for SceneGlow's emissive
/// variants, their term.
class _GlowSet {
  _GlowSet(this.draw, this.opaque, this.doubleSided, this.glow, this.emissive);
  final DrawPlan draw;
  final bool opaque, doubleSided;
  final double glow;
  final _GlowEmissive? emissive;

  /// An alpha-path set the mask draws over the opaque depth without
  /// writing it.
  bool get over => !opaque && glow > 0 && emissive != null;
}

/// SceneGlow's emissive variant of a set (ps 3949–3951): g = constant +
/// emissive.r · [scale], × the alpha-test factor ([alpha] 1) or diffuse.a
/// ([alpha] 2), the diffuse sampled with the set's UV keys.
class _GlowEmissive {
  _GlowEmissive(this.map, this.scale, this.alpha);
  final TextureRef map;
  final double scale;
  final int alpha;
}

/// S1's display steps after the resolve, as its look runs them on
/// flutter_scene (formats/telltale/visual/post.md "Passes"): the glow (the
/// mask, CreateBufferRGBM, GlowPrepare, three separable RGBM blurs and the
/// composite), the depth of field over the opaque prepass's linear depth,
/// FX_PostColor, then SMAA (or FXAA: flutter_scene's stands in for S1's
/// level-1 pass, as in the look).
extension _TtPostPlan on LookPasses {
  /// The set's glow entry as the look's glow update makes it, or null when
  /// it draws only its depth into the mask.
  static _GlowSet glowSet(
    DrawPlan draw,
    TtMaterial tt,
    AgentLook look,
    int mode,
    bool opaque,
    bool doubleSided,
    double emissiveKey,
  ) {
    final inst = look.textureInstance(tt.diffuseTexture);
    final g =
        (inst.glow >= 0 ? inst.glow : tt.glowIntensity) *
        look.vertexAlpha *
        inst.alpha;
    final em = tt.emissive;
    final glows = g > 0 || (em != null && opaque);
    if (!glows) return _GlowSet(draw, opaque, doubleSided, 0, null);
    _GlowEmissive? emissive;
    // An alpha-tested opaque set glows only where its texture passes the
    // test (SceneGlow's ALPHA_TEST variant), not as a box round the set.
    if (em != null || !opaque || modeAlphaTests(mode)) {
      final alphaTest = opaque
          ? modeAlphaTests(mode)
          : modeAlphaTests(mode) && !modeHasVarAlpha(mode);
      emissive = _GlowEmissive(
        LookPasses._file(em, white: true),
        em != null ? ttEmissiveIntensity * emissiveKey / 2 : 0,
        alphaTest
            ? 1
            : modeHasVarAlpha(mode) && !opaque
            ? 2
            : 0,
      );
    }
    return _GlowSet(draw, opaque, doubleSided, g, emissive);
  }

  /// The passes after the main pass: the resolve and the display steps, the
  /// last into the back buffer. The look [mod] of a build-time mod stands in
  /// the place of the resolve and the glow.
  List<PassPlan> _displayPasses(
    LookFrame frame,
    List<_GlowSet> sets,
    Map<String, TargetSpec> targets,
    MirroredCamera camera,
    String cameraAgent,
    double far,
    GamePrefs? prefs, {
    required LookSlot? mod,
    required FrameSource source,
    required String output,
    required bool ui,
    required bool aaRun,
    bool prepass = false,
  }) {
    final sc = frame.scene;
    // The frame's final anti-aliasing (the prefs at render quality level 0)
    // where this scene is in its run (look_views.dart).
    final aa = !aaRun
        ? FinalAntiAliasing.none
        : antiAliasing ??
              finalAntiAliasingFor(
                prefOn: switch (prefs?.value('FX anti-aliasing')) {
                  final bool b => b,
                  _ => true,
                },
                type: switch (prefs?.value('FX anti-aliasing Type')) {
                  final num n => n.toInt(),
                  _ => 0,
                },
                level: 0,
              );
    final lookups = aa == FinalAntiAliasing.smaa ? _smaaLookups(slice) : null;
    // The render camera's DOF keys when it has DOF on, else the scene's.
    final dof = ui
        ? null
        : dofFor(
            afterEffects: sc.afterEffectsEnabled,
            camera: DofKeys.camera(frame.valueOf, cameraAgent),
            scene: sc.dof,
            vignetteMax: sc.dofVignetteMax,
            clipFar: switch (frame.valueOf(cameraAgent, 'Clip Plane - Far')) {
              final num n => n.toDouble(),
              _ => 600,
            },
            width: width,
            height: height,
          );
    final visible = [
      for (final s in sets)
        if (s.glow > 0 || s.emissive != null) ...[
          s.glow,
          if ((s.emissive?.scale ?? 0) > 0) 1.0,
        ],
    ];
    final glow =
        !ui &&
        glowEnabled(
          sc.afterEffectsEnabled,
          visible,
          bloomIntensity: sc.bloomIntensity,
        );
    final post = postColorFor(sc);
    // The glow combine hands FX_PostColor its unclamped colour when both
    // run (S1's RGBM target holds up to 16; PostColor saturates last): the
    // display steps go float for the frame and PostColor rounds to 8 bits.
    final extended = this.prefs.extendedRange;
    final carry = extended || post != null && (mod != null || glow);
    // The mask's alpha-path sets MAX over the opaque linear depth
    // (`_glowOver`), which the occlusion pass writes with its prepass.
    final over = glow && sets.any((s) => s.over);
    final steps = <List<PassPlan> Function(String input, String output)>[
      if (mod != null)
        // alloc: the display steps are made each frame (kept draws after)
        (i, o) => _modLookPasses(
          mod,
          sets,
          targets,
          camera,
          source,
          dof: dof,
          post: post,
          output: o,
          prepass: prepass,
        ),
      if (mod == null && glow)
        (i, o) => [
          if (over && !prepass) _linearDepth(sets, targets, camera, far),
          ..._glowPasses(
            sets,
            sc,
            i,
            o,
            targets,
            carry,
            prepass,
            over ? camera : null,
          ),
        ],
      if (dof != null)
        (i, o) => [
          if (mod == null && !prepass && !over)
            _linearDepth(sets, targets, camera, far),
          ..._dofPasses(dof, i, o, targets),
        ],
      // Through our grading program (post_color_draws.dart), as
      // GameApp.exe's layers take it: premultiplied.
      if (post != null)
        (i, o) => [
          _pass(
            'post_color',
            [Attachment(_n(o))],
            null,
            [
              postColorDraw(
                label: 'post_color',
                source: _tex(i),
                sampler: _linearClamp,
                post: _gradingOf(
                  post,
                  mod?.passes.grade,
                  carry: carry,
                  extended: extended,
                ),
                width: width,
                height: height,
              ),
            ],
          ),
        ],
      if (lookups != null)
        (i, o) => _smaaPasses(lookups, i, o, targets, extended: extended),
      // S1's level-1 FXAA is not ported: flutter_scene's stands in, as in
      // the look.
      if (aa == FinalAntiAliasing.fxaa)
        (i, o) => [
          _pass(
            'fxaa',
            [Attachment(_n(o))],
            null,
            [
              _fullscreen(
                'fxaa',
                LookPrograms.fxaa,
                TargetSpec(width, height, 'R8G8B8A8_UNORM'),
                StageResources(
                  blocks: {
                    'FxaaInfo': Float32List.fromList([
                      1 / width,
                      1 / height,
                      0,
                      0,
                    ]).buffer.asUint8List(),
                  },
                  textures: {'scene_color': _tex(i)},
                  samplers: {0: _linearClamp},
                ),
              ),
            ],
          ),
        ],
    ];
    // The display targets are named by their format: a scene drawn after
    // this one in the frame reuses them only so.
    final f = carry ? 'f' : '';
    var current = steps.isEmpty
        ? output
        : mod != null
        ? 'hdr'
        : 'display0$f';
    final passes = <PassPlan>[
      if (mod == null)
        _pass(
          'resolve',
          [
            Attachment(_n(current), clear: const [0, 0, 0, 1]),
          ],
          null,
          [
            // The extended range copies the layer without the resolve's clamp
            // at 1. The glow's composite takes its input at 1 and below, as
            // the exe's does, and keeps the glow above 1 itself.
            if (extended && !glow)
              postColorDraw(
                label: 'resolve',
                source: _tex('hdr'),
                sampler: _linearClamp,
                post: PostColor.extendedCopy,
                width: width,
                height: height,
              )
            else
              _resolve(),
          ],
        ),
    ];
    for (final (k, step) in steps.indexed) {
      final out = k == steps.length - 1 ? output : 'display${k + 1}$f';
      for (final n in [current, out]) {
        targets[_n(n)] ??= TargetSpec(
          width,
          height,
          carry ? 'R16G16B16A16_FLOAT' : 'R8G8B8A8_UNORM',
        );
      }
      passes.addAll(step(current, out));
      current = out;
    }
    return passes;
  }

  List<PassPlan> _glowPasses(
    List<_GlowSet> sets,
    SceneLook sc,
    String input,
    String output,
    Map<String, TargetSpec> targets,
    bool carry,
    bool prepass,
    // The camera when the alpha-path sets draw in their own MAX pass.
    MirroredCamera? overCamera,
  ) {
    int at(int v) => v < 1 ? 1 : v;
    final w = width, h = height;
    targets
      ..[_n('glow_mask')] = TargetSpec(w, h, 'R8G8B8A8_UNORM')
      ..[_n('glow_depth')] = TargetSpec(w, h, 'D32_FLOAT_S8X24_UINT')
      ..[_n('glow_t2')] = TargetSpec(w, h, 'R8G8B8A8_UNORM')
      ..[_n('glow_l1')] = TargetSpec(at(w ~/ 2), at(h ~/ 2), 'R8G8B8A8_UNORM');
    for (final (k, d) in const [4, 8, 16].indexed) {
      for (final n in ['glow_tmp$k', 'glow_level$k']) {
        targets[_n(n)] = TargetSpec(
          at(w ~/ d),
          at(h ~/ d),
          'R16G16B16A16_FLOAT',
        );
      }
    }
    TargetSpec t(String n) => targets[_n(n)]!;
    Uint8List vec4(double x, double y) =>
        Float32List.fromList([x, y, 0, 0]).buffer.asUint8List();
    RenderPassPlan step(
      String name,
      String target,
      String pixel,
      Map<String, TextureRef> textures, [
      Map<String, Uint8List> blocks = const {},
    ]) => _pass(
      name,
      [Attachment(_n(target))],
      null,
      [
        _fullscreen(
          name,
          pixel,
          t(target),
          StageResources(
            blocks: blocks,
            textures: textures,
            samplers: {
              for (var i = 0; i < textures.length; i++) i: _linearClamp,
            },
          ),
        ),
      ],
    );
    final passes = <PassPlan>[
      _glowMask(sets, prepass, overCamera != null),
      if (overCamera != null) _glowOver(sets, overCamera, targets),
      // S1: T2 = E(√C·0.25) of the unclamped scene colour.
      step('glow_rgbm', 'glow_t2', LookPrograms.rgbmEncode, {
        'scene_color': _tex('hdr'),
      }),
      // S2: L1 at W/2.
      step(
        'glow_prepare',
        'glow_l1',
        LookPrograms.glowPrepare(overCamera != null),
        {
          'rgbm_color': _tex('glow_t2'),
          'glow_mask': _tex('glow_mask'),
          if (overCamera != null) 'glow_over': _tex('glow_over'),
        },
        {'GlowPrepareInfo': vec4(sc.bloomThreshold, sc.bloomIntensity)},
      ),
    ];
    // S3–S5: each level blurs the one above into half its size, then
    // vertically in place (offsets in destination texels).
    var source = 'glow_l1';
    for (var k = 0; k < 3; k++) {
      final tmp = 'glow_tmp$k', level = 'glow_level$k';
      passes
        ..add(
          step(
            '${tmp}_h',
            tmp,
            LookPrograms.rgbmBlur,
            {'source_level': _tex(source)},
            {'GlowBlurInfo': vec4(1 / t(tmp).width, 0)},
          ),
        )
        ..add(
          step(
            '${level}_v',
            level,
            LookPrograms.rgbmBlur,
            {'source_level': _tex(tmp)},
            {'GlowBlurInfo': vec4(0, 1 / t(level).height)},
          ),
        );
      source = level;
    }
    // S6: the composite, in display space.
    passes.add(
      step(
        'glow_composite',
        output,
        LookPrograms.glowComposite,
        {
          'input_color': _tex(input),
          'rgbm_color': _tex('glow_t2'),
          'level1': _tex('glow_l1'),
          'level2': _tex('glow_level0'),
          'level3': _tex('glow_level1'),
          'level4': _tex('glow_level2'),
        },
        {'CompositeInfo': vec4(carry ? 16 : 1, 0)},
      ),
    );
    return passes;
  }

  /// S1's SMAA (formats/telltale/visual/post.md "SMAA as the exe sets it
  /// up"): edge detection and blend weights into full-size RGBA8 targets,
  /// cleared, then the final blend into the frame.
  List<PassPlan> _smaaPasses(
    (TextureRef, TextureRef) lookups,
    String input,
    String output,
    Map<String, TargetSpec> targets, {
    required bool extended,
  }) {
    for (final n in ['smaa_edges', 'smaa_blend']) {
      targets[_n(n)] = TargetSpec(width, height, 'R8G8B8A8_UNORM');
    }
    // In the extended range the edges come from the display values clamped
    // and rounded to 8 bits, as the SDR picture holds them.
    final info = Float32List.fromList([
      1 / width,
      1 / height,
      width.toDouble(),
      height.toDouble(),
      // alloc: S1's post passes are made each frame
      if (extended) ...[1, 0, 0, 0],
    ]).buffer.asUint8List();
    RenderPassPlan step(
      String name,
      String target,
      String pixel,
      Map<String, TextureRef> textures,
      Map<int, SamplerState> samplers, {
      bool clear = true,
    }) => _pass(
      name,
      [
        Attachment(_n(target), clear: clear ? const [0, 0, 0, 0] : null),
      ],
      null,
      [
        _fullscreen(
          name,
          pixel,
          targets[_n(target)]!,
          StageResources(
            blocks: {'SmaaInfo': info},
            textures: textures,
            samplers: samplers,
          ),
        ),
      ],
    );
    return [
      // Through our edge program (smaa_edges.frag).
      _pass(
        'smaa_edges',
        // alloc: S1's post passes are made each frame (kept draws after)
        [
          // alloc: as above
          Attachment(_n('smaa_edges'), clear: const [0, 0, 0, 0]),
        ],
        null,
        // alloc: as above
        [
          fullScreenDraw(
            label: 'smaa_edges',
            pixel: smaaEdgesProgram,
            // alloc: as above
            blocks: {'FrameSmaa': info},
            // alloc: as above
            textures: {'source': _tex(input)},
            samplers: const {0: _linearClamp},
            width: width,
            height: height,
          ),
        ],
      ),
      step(
        'smaa_blend',
        'smaa_blend',
        LookPrograms.smaaWeights,
        {
          'edges_texture': _tex('smaa_edges'),
          'area_texture': lookups.$1,
          'search_texture': lookups.$2,
        },
        {0: _linearClamp, 1: _linearClamp, 2: _pointClamp},
      ),
      step(
        'smaa_final',
        output,
        LookPrograms.smaaBlend,
        {'input_color': _tex(input), 'blend_weights': _tex('smaa_blend')},
        {0: _linearClamp, 1: _linearClamp},
        clear: false,
      ),
    ];
  }

  /// The slice's SMAA lookups (the game's smaa_area_lookup and
  /// smaa_search_lookup) as their exact bytes, once per slice; null when
  /// the slice doesn't carry them.
  static (TextureRef, TextureRef)? _smaaLookups(String slice) =>
      _lookups.putIfAbsent(slice, () {
        ConstantTexture? read(String stem) {
          final f = sliceGameFile(slice, 'textures/$stem.ktx2');
          if (f == null) return null;
          final img = ktx2Rgba8(f.bytes());
          return ConstantTexture(
            'R8G8B8A8_UNORM',
            img.rgba,
            width: img.width,
            height: img.height,
          );
        }

        final area = read('smaa_area_lookup');
        final search = read('smaa_search_lookup');
        return area == null || search == null ? null : (area, search);
      });
  static final _lookups = <String, (TextureRef, TextureRef)?>{};

  /// The opaque prepass's linear depth (view depth along the camera's
  /// forward, cleared to the far plane): the opaque sets through TtMesh's
  /// depth surface (its alpha cut), as flutter_scene's prepass draws them;
  /// alpha draws that write depth never reach it.
  RenderPassPlan _linearDepth(
    List<_GlowSet> sets,
    Map<String, TargetSpec> targets,
    MirroredCamera camera,
    double far,
  ) {
    targets[_n('linear_depth')] = TargetSpec(width, height, 'R32_FLOAT');
    final f = camera.forward;
    final info = Float32List.fromList([f.x, f.y, f.z, 0]).buffer.asUint8List();
    return _pass(
      'linear_depth',
      [
        Attachment(_n('linear_depth'), clear: [far, 0, 0, 1]),
      ],
      _on(const Attachment('depth', clearDepth: 1, clearStencil: 0)),
      [
        for (final s in sets)
          if (s.opaque)
            DrawPlan(
              label: 'linear depth ${s.draw.label}',
              vertex: s.draw.vertex,
              pixel: LookPrograms.viewDepth,
              geometry: s.draw.geometry,
              state: DrawState(
                cull: s.doubleSided ? 'none' : 'back',
                frontCounterClockwise: true,
                blends: const [Blend()],
              ),
              viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
              vertexResources: s.draw.vertexResources,
              pixelResources: StageResources(
                blocks: {...s.draw.pixelResources.blocks, 'DepthInfo': info},
                textures: s.draw.pixelResources.textures,
                samplers: s.draw.pixelResources.samplers,
              ),
            ),
      ],
    );
  }

  /// S1's DOF chain (post passes 39, 41, 42/43, 46/47) and FX_PostColor's
  /// DOF composite, all RGBA8 at the render quality's sizes (level 0).
  List<PassPlan> _dofPasses(
    DofParams p,
    String input,
    String output,
    Map<String, TargetSpec> targets,
  ) {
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
                i: point.contains(n) ? _pointClamp : _linearClamp,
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
            samplers: const {0: _linearClamp, 1: _pointClamp, 2: _pointClamp},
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
              samplers: {for (var i = 0; i < 5; i++) i: _linearClamp},
            ),
          ),
        ],
      ),
    );
    return passes;
  }

  /// The mask: every opaque-path set writes its g over its own depth (the
  /// nearest wins), then the alpha-path sets with a glow add theirs over
  /// that depth without writing it (`g + m − g·m`, MAX's stand-in where the
  /// slice's cook has no MAX pass), or, with [maxPass], leave theirs to
  /// `_glowOver`. Over the occlusion pass's opaque [prepass], only the sets
  /// with a glow or an emissive term draw, tested against its depth without
  /// writing it (the look's mask over the prepass).
  RenderPassPlan _glowMask(List<_GlowSet> sets, bool prepass, bool maxPass) {
    DrawPlan draw(_GlowSet s, bool over) {
      final mode = _TtGlowKeep._modeOf(s, over, prepass);
      final kept = _keptGlow(_glowMasks, s, mode);
      if (kept != null) return kept;
      final e = s.emissive;
      final block = _glowBlock(_glowValuesOf(s));
      final pixel = e != null
          ? _glowEmissive(s, e, block)
          : StageResources(blocks: {'MaskInfo': block});
      final plan = DrawPlan(
        label: 'glow mask ${s.draw.label}',
        vertex: s.draw.vertex,
        pixel: e != null
            ? LookPrograms.glowEmissiveMask
            : LookPrograms.glowMask,
        geometry: s.draw.geometry,
        state: DrawState(
          cull: s.doubleSided ? 'none' : 'back',
          frontCounterClockwise: true,
          depthWrite: !over && !prepass,
          depthFunc: 'lessEqual',
          blends: [
            over
                ? const Blend(
                    enabled: true,
                    color: ['one', 'invSrcColor', 'add'],
                    alpha: ['one', 'invSrcAlpha', 'add'],
                  )
                : const Blend(),
          ],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        vertexResources: s.draw.vertexResources,
        pixelResources: pixel,
      );
      _keepGlow(
        _glowMasks,
        s,
        _GlowKept(plan, block, mode, width, height, e?.map),
      );
      return plan;
    }

    _glowPass++;

    return _pass(
      'glow_mask',
      [
        _on(const Attachment('glow_mask', clear: [0, 0, 0, 0])),
      ],
      prepass
          ? _on(const Attachment('depth'))
          : _on(const Attachment('glow_depth', clearDepth: 1, clearStencil: 0)),
      [
        for (final s in sets)
          if (s.opaque &&
              (!prepass || s.glow > 0 || (s.emissive?.scale ?? 0) > 0))
            draw(s, false),
        if (!maxPass)
          for (final s in sets)
            if (s.over) draw(s, true),
      ],
    );
  }

  /// SceneGlow's MAX over the mask's alpha-path sets (formats/telltale/
  /// visual/post.md "Mask"), which the GPU API here has no blend for: each
  /// set's fragments in front of the opaque prepass (its [camera]'s linear
  /// depth, tested in the program) write g at depth 1 − g, so the largest
  /// wins; GlowPrepare takes the larger of this and the opaque mask. A
  /// double-sided set's front and back faces then give the larger of their
  /// two g, not their screen sum.
  RenderPassPlan _glowOver(
    List<_GlowSet> sets,
    MirroredCamera camera,
    Map<String, TargetSpec> targets,
  ) {
    targets
      ..[_n('glow_over')] = TargetSpec(width, height, 'R8G8B8A8_UNORM')
      ..[_n('glow_over_depth')] = TargetSpec(
        width,
        height,
        'D32_FLOAT_S8X24_UINT',
      );
    // The camera's axis goes by its role. A draw kept from frame to frame
    // binds the axis of this frame.
    final f = camera.forward;
    _glowAxis
      ..[0] = f.x
      ..[1] = f.y
      ..[2] = f.z
      ..[3] = 0;
    // alloc: once per target tag
    final axisRole = _glowAxisRoles[_tag] ??= FrameRole(_n('S1 GlowMaxInfo'));
    giveRole(_frameBlocks, axisRole, _slots.roleCopy(axisRole, _glowAxisBytes));
    final axis = axisRole.block;
    DrawPlan draw(_GlowSet s) {
      final mode = _TtGlowKeep._modeOf(s, true, false);
      final kept = _keptGlow(_glowOvers, s, mode);
      if (kept != null) return kept;
      final block = _glowBlock(_glowValuesOf(s));
      final plan = DrawPlan(
        label: 'glow over ${s.draw.label}',
        vertex: s.draw.vertex,
        pixel: LookPrograms.glowEmissiveMax,
        geometry: s.draw.geometry,
        state: DrawState(
          cull: s.doubleSided ? 'none' : 'back',
          frontCounterClockwise: true,
          depthFunc: 'less',
          blends: const [Blend()],
        ),
        viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
        vertexResources: s.draw.vertexResources,
        pixelResources: _glowEmissive(
          s,
          s.emissive!,
          block,
          linearDepth: _tex('linear_depth'),
          maxInfo: axis,
        ),
      );
      _keepGlow(
        _glowOvers,
        s,
        _GlowKept(plan, block, mode, width, height, s.emissive?.map),
      );
      return plan;
    }

    _glowPass++;

    return _pass(
      'glow_over',
      [
        _on(const Attachment('glow_over', clear: [0, 0, 0, 0])),
      ],
      _on(const Attachment('glow_over_depth', clearDepth: 1, clearStencil: 0)),
      [
        for (final s in sets)
          if (s.over) draw(s),
      ],
    );
  }

  /// SceneGlow's emissive variant's resources for [s], with [info] that
  /// holds its term and the diffuse UV keys, the diffuse textures, and for `_glowOver` the opaque linear
  /// depth and its axis.
  StageResources _glowEmissive(
    _GlowSet s,
    _GlowEmissive e,
    Uint8List info, {
    TextureRef? linearDepth,
    Uint8List? maxInfo,
  }) {
    return StageResources(
      blocks: {'GlowEmissiveInfo': info, 'GlowMaxInfo': ?maxInfo},
      textures: {
        'emissive_map': e.map,
        'diffuse_map': s.draw.pixelResources.textures['diffuse_map']!,
        'linear_depth': ?linearDepth,
      },
      samplers: {
        0: const SamplerState(
          minLinear: false,
          magLinear: false,
          mipLinear: false,
        ),
        1: s.draw.pixelResources.samplers[0]!,
        if (linearDepth != null)
          2: const SamplerState(
            minLinear: false,
            magLinear: false,
            mipLinear: false,
          ),
      },
    );
  }

  DrawPlan _fullscreen(
    String label,
    String pixel,
    TargetSpec target,
    StageResources resources,
  ) => DrawPlan(
    label: label,
    vertex: LookPrograms.screen,
    pixel: pixel,
    geometry: InlineGeometry(LookPasses._quad, 8, const {
      0: ('R32G32_FLOAT', 0),
    }, 6),
    state: const DrawState(
      cull: 'none',
      depthTest: false,
      depthWrite: false,
      blends: [Blend()],
    ),
    viewport: [0, 0, target.width.toDouble(), target.height.toDouble(), 0, 1],
    vertexResources: StageResources(),
    pixelResources: resources,
  );

  static const _linearClamp = SamplerState(
    mipLinear: false,
    address: ['clamp', 'clamp', 'clamp'],
  );
  static const _pointClamp = SamplerState(
    minLinear: false,
    magLinear: false,
    mipLinear: false,
    address: ['clamp', 'clamp', 'clamp'],
  );
}
