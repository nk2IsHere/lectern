part of 'realtime_mode.dart';

class _ScenePainter extends CustomPainter {
  _ScenePainter(
    this.scene, {
    required this.paintFrame,
    this.held = false,
    this.afterRender,
    this.onTiming,
    this.onRendered,
    required this.viewportOf,
  });

  /// The renderer's picture in the viewport: true for a new frame, false
  /// for a repeat, null until its first frame is done.
  final bool? Function(Canvas canvas, Rect viewport) paintFrame;

  /// The shown host's scene (nodes only: ticked, never rendered).
  final Scene scene;

  /// The game's screen in a window of the given size (screenRect).
  final Rect Function(Size size) viewportOf;

  /// Whether the game holds this frame (RenderDelay, a popped "Chore" camera
  /// layer): the exe draws nothing, so the previous image stays.
  final bool held;

  /// The frame recorder's hook after the frame painted: [paced] when it
  /// repeats the last image.
  final void Function(Scene scene, bool paced)? onRendered;

  /// `--profile`'s paint sections.
  final void Function(String section, double ms)? onTiming;

  /// Draws over the frame in its viewport (the UI overlay, the cursor).
  final void Function(Canvas canvas, Rect viewport)? afterRender;

  @override
  void paint(Canvas canvas, Size size) {
    final sw = Stopwatch()..start();
    void lap(String section) {
      onTiming?.call(section, sw.elapsedMicroseconds / 1000);
      sw.reset();
    }

    scene.update(1 / 60);
    lap('paint.sceneUpdate');
    // The game's screen, with black bars around it.
    final vp = viewportOf(size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF000000),
    );
    sw.reset();
    final fresh = paintFrame(canvas, vp);
    lap('paint.frame');
    // A picture not shown before: what the screen gains (a frame may record
    // two plans and show only the last).
    if (fresh ?? false) onTiming?.call('count.render.shown', 1);
    // The review's history and the frame recorder take the frames, a
    // repeated image as a paced one.
    if (fresh != null) onRendered?.call(scene, !fresh);
    afterRender?.call(canvas, vp);
    lap('paint.overlay');
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => !held;
}
