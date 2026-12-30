part of 'game.dart';

/// What the space of a scene is cut from. Lectern loads the space in the
/// background and keeps it on the disk.
final class SceneCut {
  SceneCut._(this._link, this._id, this.bytes);
  final GameLink _link;
  final int _id;

  /// The cut for a save. A scene can change after it.
  final Uint8List bytes;

  void _ask(GameRequest which) {
    _link._give
      ..begin()
      ..integer(_id);
    _link._request(which);
  }

  // alloc-cold: once per fight
  /// The cut without the meshes whose names begin with one of [names] and the
  /// one of these alone, or null without such a mesh.
  ({SceneCut others, SceneCut these})? split(List<String> names) {
    _link._give
      ..begin()
      ..integer(_id)
      ..texts(names);
    if (_link._request(GameRequest.spaceParts) == 0) return null;
    SceneCut next() =>
        SceneCut._(_link, _link._take.integer(), _link._take.bytes());
    return (others: next(), these: next());
  }

  /// Begins to load the space.
  void prepare() => _ask(GameRequest.prepareSpace);

  // alloc-cold: once per fight
  /// The space, or null for a cut without a surface. Lectern finishes the
  /// loading first. Take it in a frame that does not depend on the speed of
  /// the computer.
  SceneSpace? take() {
    _ask(GameRequest.takeSpace);
    final all = _link._take.bytes();
    return all.isEmpty ? null : SceneSpace.read(all);
  }
}
