part of 'tt_frame_builder.dart';

/// A scene drawn over S1's frame after the shown one: a UI scene, or
/// another 3D scene the game draws (the episode recaps' frame over
/// their flashbacks), with its own camera, look and depth, as the look
/// draws each as its own layer (formats/telltale/engine-api/scenes.md
/// "Drawing"); in the game's scene order.
class TtView {
  const TtView(this.name, this.source, this.frame, {required this.ui});

  /// The scene's file (`ui_dialog.scene`), for the passes' labels.
  final String name;
  final FrameSource source;
  final LookFrame frame;

  /// A UI scene: the look's simple path (no glow, no depth of field).
  final bool ui;
}

extension _TtViews on TtFrameBuilder {
  /// The shown scene into the back buffer, then each view drawn into its
  /// own transparent layer and laid over it; a hidden shown scene (the
  /// pause menu's SceneHide) leaves the frame cleared under its views.
  FramePlan? _framePlan(
    FrameSource source,
    LookFrame frame,
    List<TtView> views,
  ) {
    _aaOpen = true;
    _aaStarted = false;
    final c = _context = FrameContext(
      index,
      width: width,
      height: height,
      slots: _slots,
    );
    _frameBlocks = c.frameBlocks;
    final targets = c.targets;
    final passes = c.passes;
    // At a render scale under 100 % the 3D scenes (the shown one and the
    // 3D views up to the first UI scene) are built at the work size on
    // targets of their own, their picture is scaled up into the back
    // buffer, and the UI scenes draw over it at the view's pixels.
    final viewWidth = width, viewHeight = height;
    _windowAspect = viewWidth / viewHeight;
    final scale = _scaleOf(source);
    var work = scale < RenderPrefs.renderScaleFull;
    void leaveWork({required bool drawn}) {
      if (!work) return;
      work = false;
      final from = (width, height);
      width = viewWidth;
      height = viewHeight;
      // The scaled picture's target by its tagged name, from the untagged
      // side.
      final scene = _n('backbuffer');
      _tag = '';
      if (drawn) passes.addAll(_upscalePasses(targets, scene, from));
    }

    if (work) {
      width = RenderPrefs.scaledBy(viewWidth, scale);
      height = RenderPrefs.scaledBy(viewHeight, scale);
      _tag = '@w';
    }
    try {
      return _layers(source, frame, views, targets, passes, leaveWork);
    } finally {
      width = viewWidth;
      height = viewHeight;
      _tag = '';
    }
  }

  /// [_framePlan]'s scenes in order; [leaveWork] ends the scenes built at
  /// a render scale's work size (`drawn`: with their picture scaled up).
  FramePlan? _layers(
    FrameSource source,
    LookFrame frame,
    List<TtView> views,
    Map<String, TargetSpec> targets,
    List<PassPlan> passes,
    void Function({required bool drawn}) leaveWork,
  ) {
    final shown = _scenePasses(source, frame, targets, output: 'backbuffer');
    if (shown == null) {
      if (views.isEmpty) return null;
      // Nothing to scale under UI scenes alone.
      if (views.first.ui) leaveWork(drawn: false);
      targets[_n('backbuffer')] = TargetSpec(width, height, 'R8G8B8A8_UNORM');
      passes.add(
        RenderPassPlan(
          'clear',
          [
            _on(const Attachment('backbuffer', clear: [0, 0, 0, 1])),
          ],
          null,
          const [],
        ),
      );
    } else {
      passes.addAll(shown);
    }
    for (final v in views) {
      if (v.ui) leaveWork(drawn: true);
      // The views draw one after another: each reuses the frame's targets.
      final p = _scenePasses(
        v.source,
        v.frame,
        targets,
        output: 'view',
        label: 'main ${v.name}',
        view: true,
        ui: v.ui,
      );
      if (p == null) continue;
      passes
        ..addAll(p)
        ..add(
          RenderPassPlan(
            'over ${v.name}',
            [_on(const Attachment('backbuffer'))],
            null,
            [_resolve(input: 'view', over: true)],
          ),
        );
    }
    leaveWork(drawn: true);
    // The screen overlays over every scene, at the view's pixels.
    if (_screenOverlayPass(source) case final p?) passes.add(p);
    _keepDraws(passes, _frameBlocks);
    _slots.adopt(passes);
    return _context.plan;
  }

  /// The render scale of [source]'s frame in percent: the run's choice,
  /// else the player's in the game's prefs, else 100; 100 too in a slice
  /// cooked before the scaling pass.
  int _scaleOf(FrameSource source) {
    final v =
        prefs.given[RenderPrefs.renderScaleKey] ??
        source.prefs?.value(RenderPrefs.renderScaleKey, own: true);
    final percent = switch (v) {
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? RenderPrefs.renderScaleFull,
      {'mVal': final num n} => n.toInt(),
      _ => RenderPrefs.renderScaleFull,
    };
    if (percent >= RenderPrefs.renderScaleFull || !_hasUpscale) {
      return RenderPrefs.renderScaleFull;
    }
    return percent < RenderPrefs.renderScaleLeast
        ? RenderPrefs.renderScaleLeast
        : percent;
  }

  /// The 3D scenes' back buffer ([scene], [from]'s size) scaled up
  /// into the frame's, of the view's size: S1's scaling pass
  /// (mcsm_look_scene shaders/tt_upscale.frag) along the rows, then along
  /// the columns.
  List<PassPlan> _upscalePasses(
    Map<String, TargetSpec> targets,
    String scene,
    (int, int) from,
  ) {
    const rows = 'upscale_rows', format = 'R8G8B8A8_UNORM';
    final wide = targets[rows] = TargetSpec(width, from.$2, format);
    final full = targets['backbuffer'] = TargetSpec(width, height, format);
    DrawPlan pass(String input, TargetSpec target, double x, double y) =>
        _fullscreen(
          'upscale',
          TtFrameBuilder.upscaleProgram,
          target,
          StageResources(
            blocks: {
              'UpscaleInfo': Float32List.fromList([
                x,
                y,
                x * from.$1 / width + y * from.$2 / height,
                0,
              ]).buffer.asUint8List(),
            },
            textures: {'input_color': _tex(input)},
            samplers: {0: _TtPostPlan._pointClamp},
          ),
        );
    return [
      RenderPassPlan(
        'upscale rows',
        [const Attachment(rows)],
        null,
        [pass(scene, wide, 1, 0)],
      ),
      RenderPassPlan(
        'upscale columns',
        [const Attachment('backbuffer')],
        null,
        [pass(rows, full, 0, 1)],
      ),
    ];
  }

  /// Whether the scene of [sc] takes the frame's final anti-aliasing: the
  /// first unbroken run, in drawing order, of the scenes that take it (a
  /// camera and After Effects Enabled, or the scene key "FX
  /// anti-aliasing"), so the UI drawn after the run is not anti-aliased
  /// (formats/telltale/visual/post.md "Anti-aliasing"). Every drawn scene
  /// steps the run, one that draws nothing included.
  bool _aaStep(SceneLook sc) {
    final takes = sceneTakesAntiAliasing(
      hasCamera: true,
      afterEffectsEnabled: sc.afterEffectsEnabled,
      fxAntiAliasing: sc.fxAntiAliasing,
    );
    final inRun = _aaOpen && takes;
    if (takes) {
      _aaStarted = true;
    } else if (_aaStarted) {
      _aaOpen = false;
    }
    return inRun;
  }

  /// flutter_scene's resolve of [input] in its display mode: the scene's
  /// HDR target decoded into the display chain, or, [over], a view's layer
  /// (premultiplied) laid over the back buffer, blended `one, 1 − source
  /// alpha`.
  DrawPlan _resolve({String input = 'hdr', bool over = false}) => DrawPlan(
    label: over ? 'over' : 'resolve',
    vertex: 'S1/FullscreenVertex.vert',
    pixel: 'S1/FlutterSceneResolve.frag',
    // flutter_scene's full-screen quad: two triangles of vec2 positions.
    geometry: InlineGeometry(TtFrameBuilder._quad, 8, const {
      0: ('R32G32_FLOAT', 0),
    }, 6),
    state: DrawState(
      cull: 'none',
      depthTest: false,
      depthWrite: false,
      blends: [
        if (over)
          const Blend(
            enabled: true,
            color: ['one', 'invSrcAlpha', 'add'],
            alpha: ['one', 'invSrcAlpha', 'add'],
          )
        else
          const Blend(),
      ],
    ),
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
    vertexResources: StageResources(),
    pixelResources: StageResources(
      blocks: {'ResolveInfo': _TtViews.resolveInfo},
      textures: {
        'scene_color': _tex(input),
        'bloom_color': TtFrameBuilder._black,
        // The auto exposure factor's red channel: 1 (no auto exposure).
        'exposure_factor': TtFrameBuilder._white,
        'grading_lut': TtFrameBuilder._black,
      },
      samplers: {
        for (var i = 0; i < 4; i++)
          i: const SamplerState(minLinear: false, magLinear: false),
      },
    ),
  );

  /// ResolveInfo: exposure 1, tone mapping display (5), everything else off.
  static final resolveInfo =
      (Float32List(48)
            ..[0] = 1
            ..[1] = 5)
          .buffer
          .asUint8List();
}
