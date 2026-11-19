// The render host's predictions: the held one taken, given back, the next
// one, whether its reason holds, and the order of the background warm-ups.
part of 'render_host.dart';

extension _Ahead on RenderHost {
  /// The held prediction waiting behind a background warm-up of an open
  /// scene (the menu's own 17,209 draws listed again after its switch)
  /// goes first: the open scene's draws are made ready by its frames
  /// meanwhile, the coming scene's by nothing else.
  void _letPredictionFirst() {
    final p = _slot, a = _ahead;
    if (p == null || a == null || _aheadListing || _aheadPreparing) return;
    final key = a.toLowerCase();
    if (key == p.key || !_aheadWaiting.contains(p.key)) return;
    _setAside[key] = (List.of(_aheadDraws), _aheadListed, _aheadCount);
    _ahead = null;
    _aheadDraws.clear();
    _aheadWaiting
      ..remove(p.key)
      ..insert(0, key);
    _queue(p.scene);
  }

  void _take(Prediction p) {
    _slot = p;
    onPredicted?.call(p.scene);
    _queue(p.scene);
  }

  /// [p]'s loads given back (Assets.forget) and its warm-up stopped.
  void _giveBack(Prediction p, String why) {
    final key = p.key;
    if (_ahead?.toLowerCase() == key) {
      _ahead = null;
      _aheadListing = _aheadPreparing = false;
      _aheadDraws.clear();
    }
    _aheadWaiting.remove(key);
    _predictReady.remove(key);
    _remote?.forgetAhead(key);
    final n = runner.assets.forget(key);
    if (identical(_slot, p)) _slot = null;
    _log('ahead ${p.scene} given back ($why): $n textures and meshes');
    if (_ahead == null && _aheadWaiting.isNotEmpty) {
      _queue(_aheadWaiting.removeAt(0));
    }
  }

  /// The next wanted prediction whose reason holds, into the empty slot.
  void _next() {
    while (_slot == null && _wanted.isNotEmpty) {
      final p = _wanted.removeAt(0);
      if (_holds(p) && !_open.contains(p.key)) _take(p);
    }
  }

  /// Whether [p]'s source is still open (and shown, for a script's).
  bool _holds(Prediction p) {
    final src = p.source;
    if (src == null) return true;
    for (final s in view.active) {
      if (s.name.toLowerCase() == src) return !p.shown || !s.hidden;
    }
    return false;
  }
}
