part of 'look_passes.dart';

// The clear way of a view. A camera can name an agent that it has to show. The
// cut-out sets of the agents that give way to it (AgentLook.clearsWay) are then
// left out where they are on the way there (bodies/clear_way.glsl).

extension _TtClearWay on LookPasses {
  /// The block `ViewInfo` of the view [label] with [camera], which is that of the
  /// agent [name]. It has the way that the camera looks, and then the way to the
  /// place that it has to show with the radius there, 0 for none.
  Uint8List _viewInfoOf(
    String label,
    String name,
    MirroredCamera camera,
    LookFrame frame,
    KeptMap<String, SceneAgent> agents,
  ) {
    // alloc: once per view
    final view = _viewCameras[label] ??= _ViewCamera();
    final out = view.info, f = camera.forward, p = camera.position;
    out
      ..[0] = f.x
      ..[1] = f.y
      ..[2] = f.z
      ..[7] = 0;
    final radius = frame.valueOf(name, 'Clear Way Radius');
    if (radius is! num || radius <= 0) return view.infoBytes;
    final to = keySymName(frame.valueOf(name, 'Clear Way To'));
    final a = to == null ? null : agents[lowerName(to)];
    if (a == null) return view.infoBytes;
    final up = keyNum(frame.valueOf(name, 'Clear Way Height'), 0);
    out
      ..[4] = a.position[0] - p.x
      ..[5] = a.position[1] + up - p.y
      ..[6] = -a.position[2] - p.z
      ..[7] = radius.toDouble();
    return view.infoBytes;
  }

  /// The block `TtPrepassInfo` of the occlusion pass of the drawn view, which has
  /// the two vectors of its `ViewInfo`.
  Uint8List _prepassInfoOf(_ShadowView view) {
    view.prepass.setAll(0, _viewCameras[_view]!.info);
    return _viewRole(_prepassRoles, 'S1 PrepassInfo', view.prepassBytes);
  }
}
