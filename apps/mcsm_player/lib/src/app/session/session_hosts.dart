// Loading the session's scene hosts.
part of 'session.dart';

extension _SessionHosts on Session {
  /// [sceneFile]'s host: its agents' nodes only (the renderer draws the
  /// frame from the game and the slice), so a scene switch loads no meshes,
  /// textures or materials.
  Future<SceneHost> _loadHost(String sceneFile) =>
      SceneHost.load(view, _args, sceneFile, episode: episode, log: _log);

  void _uiNote(String m) {
    if (_uiNoted.add(m)) _log('ui: $m');
  }
}
