// Loading, warming and syncing the session's scene hosts.
part of 'session.dart';

extension _SessionHosts on Session {
  Future<SceneHost> _loadHost(String sceneFile) async {
    final h = await SceneHost.load(
      view,
      _args,
      sceneFile,
      episode: episode,
      log: _log,
      // S2's renderer draws the frame from the game and its own assets:
      // the host keeps the agents' nodes only, so a scene switch loads no
      // S1 meshes, textures or look. S1's draws only the shown 3D scene: the
      // hosts still draw the UI scenes and the other 3D scenes over it, and
      // a preloaded host may be one of those.
      drawn: s2 == null || !s2!.drawsUi,
    );
    h.look?.onLap = (name, ms) => onTiming?.call(name, ms);
    h.look?.shadows?.onLap = (name, ms) => onTiming?.call(name, ms);
    if (_screen case (final w, final hh)) {
      h.look?.setScreen(w * h.renderScale, hh * h.renderScale);
    }
    return h;
  }

  /// [h]'s warm-up frame (SceneHost.prewarm), once, timed as `load.prewarm`.
  Future<void> _prewarm(SceneHost h) async {
    if (h.warmed) return;
    final sw = Stopwatch()..start();
    final (w, hh) = _screen ?? (0.0, 0.0);
    await h.prewarm(width: w, height: hh);
    final ms = sw.elapsedMicroseconds / 1000;
    onTiming?.call('load.prewarm', ms);
    _log('prewarm ${h.sceneFile}: ${ms.toStringAsFixed(1)} ms');
  }

  Future<void> _syncUi() async {
    final want = <String, String>{};
    for (final sc in view.active) {
      final info = view.slice.sceneList
          .where((x) => x.name.toLowerCase() == sc.name.toLowerCase())
          .firstOrNull;
      if (info == null || info.kind != 'ui' || info.fscene == null) continue;
      want[sc.name.toLowerCase()] = sc.name;
    }
    for (final MapEntry(:key, value: name) in want.entries) {
      if (_ui.containsKey(key)) continue;
      final h = _ui[key] = await (_uiLoading[key] ??= _loadHost(name));
      _uiLoading.remove(key);
      if (_args.prewarm) await _prewarm(h);
    }
    // UI hosts stay loaded: UI scenes come and go every struggle or popup
    // and are small; only active ones draw.
  }

  void _uiNote(String m) {
    if (_uiNoted.add(m)) _log('ui: $m');
  }
}
