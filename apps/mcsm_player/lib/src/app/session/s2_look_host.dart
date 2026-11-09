import 'dart:ui' as ui;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';

/// S2's renderer in the player: each applied frame, S2's frame plan built
/// from the replica (the frame source the checks compare with the oracle)
/// and run on this GPU; the painter shows the last finished frame's back
/// buffer, its UI scenes included. The S1 host keeps the scene's particles
/// and world texts.
class S2LookHost {
  S2LookHost._(this.view, this.builder, this.runner, this._log)
    : source = S2RuntimeFrameSource(
        view.runtime,
        cameraView: () => view.shownCamera,
        // The drawn UI scenes with the draw answers' cameras, and their
        // texts as the player lays them out (S2's UI views).
        uiScenes: () => s2UiSceneViews(view.slice, [
          for (final s in view.active)
            (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
        ], (name) => view.cameras[name.toLowerCase()]),
        cursorOf: () => switch (view.cursorLook) {
          final look? when !view.cursorHidden => S2Cursor(
            x: view.cursor.x,
            y: view.cursor.y,
            texture: look.texture,
            size: look.size,
            offsetX: look.offsetX,
            offsetY: look.offsetY,
            color: look.color,
          ),
          _ => null,
        },
        textOf: (name) => switch (view.findAgent(name)) {
          final a? => view.resolveText(a),
          null => null,
        },
        lineOf: (name) => switch (view.findAgent(name)) {
          final a? => view.textLineOf(a),
          null => null,
        },
      );

  /// The S2 renderer for [slice] when it is an S2 slice with shaders.
  static S2LookHost? open(
    GameView view,
    String slice, {
    required void Function(String) log,
    S2RenderPrefs prefs = const S2RenderPrefs(),
  }) {
    final index = S2ShaderIndex.load(slice);
    if (index == null) return null;
    final builder = S2FrameBuilder(index, prefs: prefs);
    final runner = S2FrameRunner(
      S2Assets(slice, index, streams: builder.assets.streams),
    )..warn = log;
    return S2LookHost._(view, builder, runner, log);
  }

  final GameView view;
  final S2FrameBuilder builder;
  final S2FrameRunner runner;
  final S2RuntimeFrameSource source;
  final void Function(String) _log;

  /// Frames submitted and not yet done on the GPU.
  int _inFlight = 0;
  Future<void>? _pending;

  /// The replica frame the last plan was built from.
  int _built = -1;
  int skipped = 0;

  /// The game steps of frames skipped since the last built one, and the
  /// replica frame last skipped: the next build steps them too, since its
  /// motion vectors and scene clock span every step since the last build
  /// (the exe builds every frame; formats/s2/frame.md "BufferPost":
  /// sMotionBlurIntensity divides by the step).
  double _carried = 0;
  int _skippedFrame = -1;

  /// `--profile`'s sections: the builder's CPU time per pass group.
  void Function(String section, double ms)? onTiming;
  ui.Image? _image;
  Object? _shown;

  /// The painted viewport's width over height.
  double? _aspect;

  /// Sizes the back buffer for a window of [aspect] (a capture's, which
  /// shoots the back buffer whole instead of painting it).
  void fitWindow(double aspect) => _aspect = aspect;
  final _warned = <String>{};

  /// Builds and submits this frame's plan ([dt]: the frame's game step).
  /// Every frame is built, as the exe's last-frame inputs (previous view
  /// and world matrices, last frame's shadow maps) assume; only when two
  /// frames are already on the GPU is this one skipped, since the runner
  /// keeps three copies of each frame buffer.
  void frame(double dt) {
    if (_inFlight >= 2) {
      skipped++;
      onTiming?.call('count.s2.skipped', 1);
      _carried += dt;
      _skippedFrame = view.frame;
      return;
    }
    if (_aspect case final a?) builder.fitBackBuffer(a);
    source
      ..scene = view.bottomScene
      ..step = dt + _carried;
    _carried = 0;
    final S2FramePlan? plan;
    try {
      plan = builder.build(source);
    } catch (e, st) {
      _once('s2 frame build failed: $e\n$st');
      return;
    }
    for (final w in builder.warnings) {
      _once('s2: $w');
    }
    if (onTiming case final t?) {
      for (final MapEntry(:key, :value) in builder.timings.entries) {
        t('s2.$key', value);
      }
      // The last finished frame's command recording and GPU time.
      t('s2.record', runner.lastRecordMs);
      t('s2.gpu', runner.lastGpuMs);
      // Its first-use work: asset loads and pipeline creation.
      t('s2.recordLoad', runner.lastLoadMs);
      t('s2.pipelines', runner.lastPipelineMs);
      t('s2.prepare', runner.lastPrepareMs);
      t('s2.record.setup', runner.lastSetupMs);
      t('s2.record.render', runner.lastRenderMs);
      t('s2.record.compute', runner.lastComputeMs);
      t('count.s2.draws', runner.lastDraws.toDouble());
      t('count.s2.dispatches', runner.lastDispatches.toDouble());
    }
    _built = view.frame;
    if (plan == null) return;
    // What agents new to the frame could draw is made ready first, so a cut
    // to them later does not stall (this frame takes it instead).
    if (builder.potentialDraws.isNotEmpty) {
      runner.prepare(builder.potentialDraws).catchError((Object e) {
        _once('s2 prepare failed: $e');
      });
    }
    _inFlight++;
    _pending = runner
        .run(plan, present: S2Targets.backbuffer)
        .then(
          (_) => _inFlight--,
          onError: (Object e, StackTrace st) {
            _inFlight--;
            _once('s2 frame failed on the GPU: $e\n$st');
          },
        );
  }

  /// Makes ready what every agent of [scene] could draw, shown or hidden
  /// (S2FrameBuilder.sceneDraws), when the scene comes on screen (still
  /// hidden, maybe, behind its opening black-out):
  /// the switch's hold takes the shaders, meshes and textures the exe reads
  /// in its blocking scene open, so the scene's later frames (the first
  /// after a RenderDelay, a cut to new agents) don't stall play while the
  /// game's clamped dt loses the wall time (formats/s2/exe.md "The recap
  /// at the wall clock"). Timed as `load.s2warm`.
  Future<void> warm(String scene) async {
    final sw = Stopwatch()..start();
    source
      ..scene = scene
      ..step = 0;
    final List<S2DrawPlan> draws;
    try {
      draws = builder.sceneDraws(source);
    } catch (e, st) {
      _once('s2 scene warm-up failed: $e\n$st');
      return;
    }
    try {
      await runner.prepare(draws);
    } catch (e) {
      _once('s2 prepare failed: $e');
    }
    final ms = sw.elapsedMicroseconds / 1000;
    onTiming?.call('load.s2warm', ms);
    _log(
      's2 warm-up $scene: ${draws.length} draws, '
      '${ms.toStringAsFixed(1)} ms',
    );
  }

  /// Waits for the frames on the GPU (a capture steps only after them, so
  /// it never skips one).
  Future<void> settle() async {
    while (_inFlight > 0) {
      await _pending;
    }
  }

  /// A capture's picture of the replica's current frame: the frame on the
  /// GPU awaited, this frame built and run if it was skipped meanwhile.
  Future<ui.Image?> finish(double dt) async {
    await _pending;
    if (_built != view.frame) {
      // A skipped frame's step is carried already.
      frame(_skippedFrame == view.frame ? 0 : dt);
      await _pending;
    }
    return runner.presented?.asImage();
  }

  void _once(String m) {
    if (_warned.add(m)) _log(m);
  }

  /// Draws the last finished frame into [viewport]: true when it is a new
  /// one, false when it repeats the last painted, null before the first
  /// (the review's history keeps each frame once).
  bool? paint(ui.Canvas canvas, ui.Rect viewport) {
    // The next frames' back buffer takes the window's shape, as the exe's
    // does, so FinalResolve letterboxes and nothing stretches.
    if (viewport.height > 0) _aspect = viewport.width / viewport.height;
    final t = runner.presented;
    if (t == null) return null;
    final fresh = !identical(t, _shown);
    if (fresh) {
      _image?.dispose();
      _image = t.asImage();
      _shown = t;
    }
    final img = _image!;
    canvas.drawImageRect(
      img,
      ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      viewport,
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    return fresh;
  }

  void dispose() {
    _image?.dispose();
    _image = null;
  }
}
