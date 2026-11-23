// Loading the session's scene hosts.
part of 'session.dart';

extension _SessionHosts on Session {
  /// [sceneFile]'s host. A scene switch loads no meshes, textures or
  /// materials.
  Future<SceneHost> _loadHost(String sceneFile) =>
      SceneHost.load(view, sceneFile, episode: episode);

  void _uiNote(String m) {
    if (_uiNoted.add(m)) _log('ui: $m');
  }
}
