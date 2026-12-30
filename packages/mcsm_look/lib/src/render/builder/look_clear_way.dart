part of 'look_passes.dart';

// The clear way of a view. A camera can name an agent that it has to show. The
// cut-out sets of the agents that give way to it (AgentLook.clearsWay) are then
// left out where they are on the way there (bodies/clear_way.glsl).

extension _TtClearWay on LookPasses {
  /// The part of the depth of the near leaves in which one fades.
  static const _fades = 0.2;

  /// The block `ViewInfo` of the view [label] with [camera], which is that of the
  /// agent [name]. It has the way that the camera looks, the way to the place that
  /// it has to show with the radius there, and the depth of the near leaves with
  /// the part in which they fade, 0 without a clear way.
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
      ..[9] = 0;
    final to = keySymName(frame.valueOf(name, 'Clear Way To'));
    final a = to == null ? null : agents[lowerName(to)];
    if (a == null) return view.infoBytes;
    final up = keyNum(frame.valueOf(name, 'Clear Way Height'), 0);
    final radius = keyNum(frame.valueOf(name, 'Clear Way Radius'), 0);
    final near = keyNum(frame.valueOf(name, 'Clear Way Near'), 0);
    final x = a.position[0] - p.x, y = a.position[1] + up - p.y;
    final z = -a.position[2] - p.z, depth = x * f.x + y * f.y + z * f.z;
    if (depth <= 0) return view.infoBytes;
    final whole = near * depth;
    out
      ..[4] = x
      ..[5] = y
      ..[6] = z
      ..[7] = radius
      ..[8] = whole
      ..[9] = math.max(whole * _fades, 1e-3);
    return view.infoBytes;
  }

  /// The block `TtPrepassInfo` of the occlusion pass of the drawn view, which has
  /// the vectors of its `ViewInfo`.
  Uint8List _prepassInfoOf(_ShadowView view) {
    view.prepass.setAll(0, _viewCameras[_view]!.info);
    return _viewRole(_prepassRoles, 'S1 PrepassInfo', view.prepassBytes);
  }
}
