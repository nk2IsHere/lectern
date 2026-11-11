part of 'realtime_mode.dart';

class _ScenePainter extends CustomPainter {
  _ScenePainter(
    this.scene,
    this.camera, {
    this.held = false,
    this.beforeRender,
    this.onSize,
    this.afterRender,
    this.onTiming,
    this.onRendered,
    this.s2Paint,
    required this.viewportOf,
  });

  /// S2's renderer's picture in the viewport, drawn instead of [scene]'s
  /// render (null for S1): true for a new frame, false for a repeat, null
  /// until its first frame is done.
  final bool? Function(Canvas canvas, Rect viewport)? s2Paint;
  final Scene scene;

  /// The game's screen in a window of the given size (screenRect).
  final Rect Function(Size size) viewportOf;

  /// Whether the game holds this frame (RenderDelay, a popped "Chore" camera
  /// layer): the exe draws nothing, so the previous image stays. The scene
  /// graph already has the held frame's state (the next shot's poses and
  /// blocking), so a rebuild meanwhile (a pause, a panel action, a dump)
  /// keeps the last painted layer instead of drawing that state through the
  /// last presented camera.
  final bool held;

  /// The frame recorder's hook after the scene rendered (null when it isn't
  /// recording): [paced] when flutter_scene re-presented the last image.
  final void Function(Scene scene, bool paced)? onRendered;

  /// `--profile`'s paint sections.
  final void Function(String section, double ms)? onTiming;
  final Camera? camera;

  /// Runs after this frame's scene tick and before its render (the look's
  /// per-caster shadow maps).
  final void Function({Camera? camera, Size? viewport})? beforeRender;

  /// The paint size in pixels, each frame (the receivers' sRandomLookup scale).
  final void Function(double width, double height)? onSize;

  /// Draws over the rendered scene in its viewport (the UI overlay).
  final void Function(Canvas canvas, Rect viewport)? afterRender;

  @override
  void paint(Canvas canvas, Size size) {
    final c = camera;
    // S2's frame draws its UI scenes without a 3D camera (the pause menu).
    if (c == null && s2Paint == null) return;
    final sw = Stopwatch()..start();
    void lap(String section) {
      onTiming?.call(section, sw.elapsedMicroseconds / 1000);
      sw.reset();
    }

    // Tick first so the shadow maps see this frame's transforms and joints;
    // render then skips its own tick.
    scene.update(1 / 60);
    lap('paint.sceneUpdate');
    final ratio =
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    // The game's screen, with black bars around it.
    final vp = viewportOf(size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );
    onSize?.call(vp.width * ratio, vp.height * ratio);
    sw.reset();
    // GPU pacing (flutter_scene re-presents the previous image while a frame
    // is still in flight): logged per frame, a held 3D frame repeats. A held
    // frame draws nothing, so it runs no shadow maps either: they would be
    // wasted, and would upload joints and shadow rows under frames still in
    // flight.
    if (s2Paint case final p?) {
      final fresh = p(canvas, vp);
      lap('paint.s2');
      // A picture not shown before: what the screen gains (a frame may
      // record two plans and show only the last).
      if (fresh ?? false) onTiming?.call('count.s2.shown', 1);
      // The review's history and the frame recorder take S2's frames too,
      // a repeated image as a paced one.
      if (fresh != null) onRendered?.call(scene, !fresh);
      afterRender?.call(canvas, vp);
      lap('paint.overlay');
      return;
    }
    if (c == null) return;
    final held = sceneHoldsFrame(scene, vp);
    if (!held) beforeRender?.call(camera: c, viewport: vp.size);
    lap('paint.shadows');
    final paced = scene.pacedFrameCount;
    scene.render(c, canvas, viewport: vp);
    lap('paint.sceneRender');
    // The render graph's passes (CPU encode time and draw calls).
    if (onTiming case final f? when scene.pacedFrameCount == paced) {
      for (final v in scene.renderStats.latest?.views ?? const []) {
        for (final p in v.passes) {
          f('r.${p.name}', p.cpuMicros / 1000);
          f('draws.r.${p.name}', p.counters.draws.toDouble());
        }
      }
      sw.reset();
    }
    if (scene.pacedFrameCount != paced) onTiming?.call('paced.3d', 1);
    if (held != (scene.pacedFrameCount != paced)) {
      onTiming?.call('paced.mispredicted', 1);
    }
    onRendered?.call(scene, scene.pacedFrameCount != paced);
    if (GpuStress.instance case final g? when scene.pacedFrameCount == paced) {
      if (scene.surface.lastSwapchainColorTexture(0) case final t?) g.after(t);
    }
    afterRender?.call(canvas, vp);
    lap('paint.overlay');
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => !held;
}
