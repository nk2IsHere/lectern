// A scene the renderer makes ready ahead of its open (RenderHost.predict).
/// A scene [RenderHost.predict]ed: how sure, the open scene that leads to
/// it and whether it must show, since when it is ready and since when its
/// source is gone.
class Prediction {
  Prediction(this.scene, this.rank, this.source, {required this.shown})
    : key = scene.toLowerCase();
  final String scene, key;
  final int rank;
  final String? source;
  final bool shown;
  Stopwatch? readyAt, gone;
}
