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
    final targets = <String, TargetSpec>{};
    final passes = <PassPlan>[];
    final shown = _scenePasses(source, frame, targets, output: 'backbuffer');
    if (shown == null) {
      if (views.isEmpty) return null;
      targets['backbuffer'] = TargetSpec(width, height, 'R8G8B8A8_UNORM');
      passes.add(
        RenderPassPlan(
          'clear',
          [
            const Attachment('backbuffer', clear: [0, 0, 0, 1]),
          ],
          null,
          const [],
        ),
      );
    } else {
      passes.addAll(shown);
    }
    for (final v in views) {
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
            [const Attachment('backbuffer')],
            null,
            [_resolve(input: 'view', over: true)],
          ),
        );
    }
    final frameBlocks = HashMap<Uint8List, Uint8List>.identity();
    _keepDraws(passes, frameBlocks);
    return FramePlan(targets, passes, frameBlocks: frameBlocks);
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
        'scene_color': TargetTexture(input),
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
