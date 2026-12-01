// A scene the renderer makes ready ahead of its open (RenderHost.predict).
/// A scene [RenderHost.predict]ed: how sure, the open scene that leads to
/// it and whether it must show, the game time the game needs it, since when
/// it is ready and the game time its source went.
class Prediction {
  Prediction(
    this.scene,
    this.rank,
    this.source, {
    required this.shown,
    this.at = double.infinity,
  }) : key = scene.toLowerCase();
  final String scene, key;
  int rank;
  String? source;
  bool shown;

  /// The game time at which the game needs the scene, from its
  /// `ScenePreload`, or infinity.
  double at;

  /// True while it is held past its reason, with memory to spare.
  bool kept = false;
  Stopwatch? readyAt;
  double? goneAt;

  /// Orders [a] before [b] for a slot. One whose reason holds goes first,
  /// then the higher rank, then the sooner need.
  static int order(Prediction a, Prediction b) {
    if (a.kept != b.kept) return a.kept ? 1 : -1;
    if (a.rank != b.rank) return b.rank.compareTo(a.rank);
    return a.at.compareTo(b.at);
  }
}
