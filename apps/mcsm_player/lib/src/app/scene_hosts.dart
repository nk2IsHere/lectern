/// The player's hosts of 3D scenes (episode M0 R4/R5): one per scene,
/// loaded once — ahead of time on the game's `ScenePreload`, else when the
/// game opens the scene — current while the game shows it, disposed once
/// its scene is gone.
class SceneHosts<H> {
  SceneHosts({required this.load, required this.dispose});

  final Future<H> Function(String scene) load;
  final void Function(H host) dispose;

  final _hosts = <String, H>{};
  final _loading = <String, Future<H>>{};
  String? _current;

  /// Scenes preloaded since the last change of the current scene, and in
  /// the window before it: a preload lives through one change.
  var _fresh = <String>{};
  var _previous = <String>{};

  H? get current => _current == null ? null : _hosts[_current];
  Iterable<H> get all => _hosts.values;

  /// Whether [scene]'s host is loaded.
  bool isReady(String scene) => _hosts.containsKey(scene.toLowerCase());

  Future<H> _get(String key, String scene) {
    if (_hosts[key] case final h?) return Future.value(h);
    return _loading[key] ??= load(scene).then((h) {
      _hosts[key] = h;
      _loading.remove(key);
      return h;
    });
  }

  /// [scene]'s host if it is loaded.
  H? loaded(String scene) => _hosts[scene.toLowerCase()];

  /// The loaded hosts' scenes (lower-cased files).
  Iterable<String> get keys => _hosts.keys;

  /// [scene]'s host, loaded (or awaited) as needed, without making it
  /// current or a preload (a scene drawn besides the current one).
  Future<H> ensure(String scene) => _get(scene.toLowerCase(), scene);

  /// Starts loading [scene]'s host; the caller may leave it running.
  Future<H> preload(String scene) {
    final key = scene.toLowerCase();
    _fresh.add(key);
    return _get(key, scene);
  }

  /// The 3D scenes open at the last [retain] (lower-cased).
  var _lastOpen = <String>{};

  /// [scene]'s host, loaded (or awaited) as needed, made current; null
  /// shows nothing. [open]: the 3D scenes open now (lower-cased).
  ///
  /// Preloads age when the shown scene is replaced (the old one closed, the
  /// new one not open beside it: a SceneOpen), not when a scene added over
  /// another covers or uncovers it: the Ep102 recap adds each Ep101 copy
  /// over `adv_previouslyOnMC102` a frame after removing the last one, and
  /// SceneLoader preloads two chains ahead. A preload ends once its scene
  /// is shown (it is an open scene's host then).
  Future<H?> show(String? scene, {Set<String> open = const {}}) async {
    if (scene == null) {
      _current = null;
      return null;
    }
    final key = scene.toLowerCase();
    if (key != _current) {
      final replaced =
          (_current == null || !open.contains(_current)) &&
          !_lastOpen.contains(key);
      if (replaced) {
        _previous = _fresh;
        _fresh = {};
      }
      _fresh.remove(key);
      _previous.remove(key);
    }
    final h = await _get(key, scene);
    _current = key;
    return h;
  }

  /// Disposes every loaded host but [open]'s, the current one's and recent
  /// preloads'.
  void retain(Set<String> open) {
    _lastOpen = {for (final s in open) s.toLowerCase()};
    final keep = {
      for (final s in open) s.toLowerCase(),
      ..._previous,
      ..._fresh,
      ?_current,
    };
    for (final k in [..._hosts.keys]) {
      if (!keep.contains(k)) dispose(_hosts.remove(k) as H);
    }
  }
}
