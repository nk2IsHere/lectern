part of 'realtime_mode.dart';

class _ScenePainter extends CustomPainter {
  _ScenePainter({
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

  /// The game's screen in a window of the given size (screenRect).
  final Rect Function(Size size) viewportOf;

  /// Whether the game holds this frame (RenderDelay, a popped "Chore" camera
  /// layer): the exe draws nothing, so the previous image stays.
  final bool held;

  /// The frame recorder's hook after the frame painted: [paced] when it
  /// repeats the last image.
  final void Function(bool paced)? onRendered;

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

    // The game's screen, with black bars around it. An art render keeps the
    // picture's alpha for its layers.
    final vp = viewportOf(size);
    if (!SliceIndex.artRender) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFF000000),
      );
    }
    sw.reset();
    final fresh = paintFrame(canvas, vp);
    lap('paint.frame');
    // A picture not shown before: what the screen gains (a frame may record
    // two plans and show only the last).
    if (fresh ?? false) onTiming?.call('count.render.shown', 1);
    // The review's history and the frame recorder take the frames, a
    // repeated image as a paced one.
    if (fresh != null) onRendered?.call(!fresh);
    afterRender?.call(canvas, vp);
    lap('paint.overlay');
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => !held;
}

/// The game's cursor over the UI's screens, painted with every frame.
class _CursorPainter extends CustomPainter {
  _CursorPainter(this.session, this.viewportOf);

  final Session session;
  final Rect Function(Size size) viewportOf;

  @override
  void paint(Canvas canvas, Size size) =>
      session.drawCursorOverUi(canvas, viewportOf(size));

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
