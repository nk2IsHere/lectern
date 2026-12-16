part of 'runtime_frame_source.dart';

/// The UI scenes drawn over the 3D frame, in the exe's scene order
/// (sceneDrawOrder: Scene Render Layer, render priority, activation), each
/// with its camera ([cameraOf]; a UI scene without one draws nothing).
List<(String, CameraView)> uiSceneViews(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
  CameraView? Function(String scene) cameraOf,
) {
  final ui = _uiScenes[slice] ??= {};
  return [
    for (final i in sceneDrawOrder(slice, active))
      if (ui[active[i].name] ??= _isUiScene(slice, active[i].name))
        if (cameraOf(active[i].name) case final c?) (active[i].name, c),
  ];
}

/// Per slice, the answer of [_isUiScene] for each scene name.
final _uiScenes = Expando<Map<String, bool>>('ui scenes');

// alloc-cold: once per scene name.
/// Returns true for a UI scene of [slice]. The slice's scene list gives its
/// kind, or in a slice without kinds its file starts with `ui_`.
bool _isUiScene(SliceIndex slice, String scene) =>
    scene.toLowerCase().startsWith('ui_') ||
    slice.sceneList.any(
      (s) => s.name.toLowerCase() == scene.toLowerCase() && s.kind == 'ui',
    );

/// S1's scenes drawn over the shown one ([shown]), as the look draws each
/// as its own layer: the active scenes not hidden that are UI scenes with a
/// scene file or other hosted 3D scenes, in the exe's scene order
/// (sceneDrawOrder), each with its camera ([cameraOf]; one without draws
/// nothing) and whether it is a UI scene.
List<(String, CameraView, bool)> layerSceneViews(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
  String? shown,
  CameraView? Function(String scene) cameraOf,
) {
  bool ui(String scene) => slice.sceneList.any(
    (s) =>
        s.name.toLowerCase() == scene.toLowerCase() &&
        s.kind == 'ui' &&
        s.fscene != null,
  );
  return [
    for (final i in sceneDrawOrder(slice, active))
      if (active[i].name.toLowerCase() != shown?.toLowerCase())
        if (ui(active[i].name) || isHosted3d(slice, active[i].name))
          if (cameraOf(active[i].name) case final c?)
            (active[i].name, c, ui(active[i].name)),
  ];
}

/// The session's prefs set (`prefs.prop` in the property store, which both
/// replicas keep) as GamePrefs.
final class _RuntimePrefs implements GamePrefs {
  _RuntimePrefs(this.set);
  final PropSet set;

  @override
  int get version => set.deepVersion;

  @override
  Object? value(String key, {bool own = false}) {
    final crc = symbolOfLua(key);
    return (own ? set.own(crc) : set.get(crc))?.value;
  }
}
