part of 'tt_frame_builder.dart';

/// A texture instance drawn from a camera (its `<stem> - Render Camera`
/// set, formats/telltale/visual/materials.md "Render to texture and camera
/// Exclude Agents"): the target its picture goes to and what its view is
/// made from.
final class _RenderTexture {
  _RenderTexture(this.agent, this.stem)
    : target = 'rtt $agent|$stem',
      resolve = 'rtt $agent|$stem resolve';

  /// The agent whose texture instance it is, and the instance's stem.
  final String agent, stem;

  /// Its picture's target, sampled in place of the instance's texture, and
  /// its view's main pass's label.
  final String target;

  /// The label of the pass that resolves its picture into [target].
  final String resolve;
  late final texture = TargetTexture(target);

  /// Its keys as the agent's newest look has them.
  TextureRenderKeys? keys;

  /// The Render Clear Color as an attachment's clear, made for [keys].
  List<double> clear = const [0, 0, 0, 1];

  /// The camera agent its keys name, by its name and lower-cased, as
  /// resolved for [cameraFor] (null: no agent of the scene).
  String? camera, cameraLower;
  TextureRenderKeys? cameraFor;

  /// The camera its view is drawn from this frame, and the last camera its
  /// keys named that the scene had.
  String? view, viewLower, lastCamera, lastCameraLower;

  /// Whether a shown draw samples it this frame, and whether it is listed
  /// for this frame's scene.
  bool shown = false, listed = false;
}

/// S1's render-to-texture views on the renderer, the picture the exe draws
/// (formats/telltale/visual/materials.md "Render"): before its scene's own
/// view, a texture instance's camera draws a main view of the scene (its
/// lights and shadows, the camera's Exclude Agents, the main passes alone,
/// the scene's exposure and FX Color) into a target Render Size wide (16 to
/// 2048) and `max(size / aspect, 1)` high, cleared to its Render Clear
/// Color. A cleared Render Camera leaves the RenderTexture its camera, so
/// every agent's instances are followed, shown or not. The exe draws every
/// render texture each frame; the same pictures, drawn less: only while a
/// shown draw samples it. A draw inside such a view samples the instance's
/// own texture (the data's render cameras exclude what shows their own).
extension _TtRenderTextures on TtFrameBuilder {
  /// The render texture [tt]'s diffuse instance on [agent] samples under
  /// [look], or null: none, or the view being built is a render texture's.
  _RenderTexture? _renderTextureOf(
    String agent,
    AgentLook look,
    TtMaterial tt,
  ) {
    if (_rtt != null) return null;
    // alloc: once per look (its keys are read once)
    final byMaterial = _rttOf[look] ??= HashMap.identity();
    if (byMaterial.containsKey(tt)) return byMaterial[tt];
    final keys =
        look.textureRender(tt.diffuseTexture) ??
        look.textureRender(tt.diffuseFile);
    _RenderTexture? t;
    if (keys != null) {
      final stem = _TtTextures._fileStem(tt.diffuseTexture ?? tt.diffuseFile!);
      // alloc: once per agent's instance
      t = _renderTextures['$agent|${stem.toLowerCase()}'] ??= _RenderTexture(
        agent,
        stem,
      );
      if (t.keys != keys) {
        final c = keys.clearColor;
        t
          ..keys = keys
          // alloc: once per change of its keys
          ..clear = [c.x, c.y, c.z, c.w];
      }
    }
    return byMaterial[tt] = t;
  }

  /// [t] sampled by a shown draw of this frame's scene.
  void _wantRenderTexture(_RenderTexture t) {
    t.shown = true;
    _listRenderTexture(t);
  }

  void _listRenderTexture(_RenderTexture t) {
    if (t.listed) return;
    t.listed = true;
    _rttWanted.add(t);
  }

  /// The render textures of [a]'s texture instances under [look], whether
  /// shown or not (the agent's meshes' materials, read once per look).
  List<_RenderTexture> _renderTexturesOn(
    SceneAgent a,
    AgentLook look,
    LookFrame frame,
  ) {
    final had = _rttsOn[look];
    if (had != null) return had;
    var out = const <_RenderTexture>[];
    for (final tt in _materialsOf(a, frame)) {
      final t = _renderTextureOf(a.name, look, tt);
      if (t == null || out.contains(t)) continue;
      // alloc: once per look with a render texture
      out = [...out, t];
    }
    return _rttsOn[look] = out;
  }

  /// [a]'s meshes' materials (its rig's when skinned), read once per entry.
  List<TtMaterial> _materialsOf(SceneAgent a, LookFrame frame) {
    final entry = frame.entry(a.name);
    if (entry == null) return const [];
    final had = _materialsBy[entry];
    if (had != null) return had;
    final rig = switch (entry.json['outputs']) {
      {'rig': final String r} when a.bones != null => r,
      _ => null,
    };
    // alloc: once per agent entry
    final out = <TtMaterial>[];
    for (final stem in rig == null ? a.meshes : [rig]) {
      final file = rig == null ? 'meshes/$stem.glb' : stem;
      final key = file.substring(0, file.length - 4).toLowerCase();
      final glb = _glbs.containsKey(key)
          ? _glbs[key]
          : _glbs[key] = _Glb.read(sliceFile(slice, file));
      if (glb != null) out.addAll(glb.materials.values);
    }
    return _materialsBy[entry] = out;
  }

  /// The passes of [source]'s scene's render textures this frame: each one
  /// a shown draw samples, from its camera (its clear colour without one).
  List<PassPlan> _renderTexturePasses(
    FrameSource source,
    LookFrame frame,
    Map<String, TargetSpec> targets,
  ) {
    for (final a in source.agents) {
      if (a.meshes.isEmpty) continue;
      _renderTexturesOn(
        a,
        frame.agent(a.name),
        frame,
      ).forEach(_listRenderTexture);
    }
    if (_rttWanted.isEmpty) return const [];
    final out = <PassPlan>[];
    final w0 = width, h0 = height, tag0 = _tag, view0 = _view;
    try {
      for (final t in _rttWanted) {
        final shown = t.shown;
        t
          ..shown = false
          ..listed = false;
        final keys = t.keys!;
        final scene = frame.sceneName;
        final camera =
            keys.scene != null &&
                scene != null &&
                !namesAgent(keys.scene!, scene)
            ? null
            : _rttCameraOf(t, keys, source);
        if (camera != null) {
          t
            ..lastCamera = camera
            ..lastCameraLower = t.cameraLower;
        }
        // A cleared Render Camera leaves the RenderTexture the camera it
        // had: the End mansion's chore clears it while its picture still
        // follows cam_renderToFlat.
        final from = keys.camera == null ? t.lastCamera : camera;
        final fromLower = keys.camera == null
            ? t.lastCameraLower
            : t.cameraLower;
        if (!shown) continue;
        double read(String key, double d) =>
            switch (from == null ? null : frame.valueOf(from, key)) {
              final num n => n.toDouble(),
              _ => d,
            };
        final aspect = read('Aspect Ratio', 0);
        final w = keys.size.clamp(16, 2048);
        final h = math
            .max(w / (aspect > 0 ? aspect : _windowAspect), 1.0)
            .toInt();
        targets[t.target] = TargetSpec(w, h, 'R8G8B8A8_UNORM');
        if (from == null) {
          // No camera (never set, or not an agent of the scene): its clear
          // colour.
          if (keys.camera != null) {
            warnings.add(
              'look: render texture ${t.target}: no camera ${keys.camera} '
              'in ${scene ?? 'the scene'}',
            );
          }
          out.add(
            _pass(
              t.target,
              [Attachment(t.target, clear: t.clear)],
              null,
              const [],
            ),
          );
          continue;
        }
        width = w;
        height = h;
        // alloc: once per size
        _tag = _rttTags[(w, h)] ??= '@rtt${w}x$h';
        _rtt = t
          ..view = from
          ..viewLower = fromLower;
        try {
          out.addAll(
            _scenePasses(
              source,
              frame,
              targets,
              output: t.target,
              label: t.target,
            )!,
          );
        } finally {
          _rtt = null;
        }
      }
    } finally {
      _rttWanted.clear();
      width = w0;
      height = h0;
      _tag = tag0;
      _view = view0;
    }
    return out;
  }

  /// The scene agent [keys]' Render Camera names (namesAgent: a name or
  /// the Symbol's hex), resolved once per change of [t]'s keys.
  String? _rttCameraOf(
    _RenderTexture t,
    TextureRenderKeys keys,
    FrameSource source,
  ) {
    if (identical(t.cameraFor, keys)) return t.camera;
    t
      ..cameraFor = keys
      ..camera = null
      ..cameraLower = null;
    final name = keys.camera;
    if (name == null) return null;
    for (final a in source.agents) {
      if (namesAgent(name, a.name)) {
        t
          ..camera = a.name
          ..cameraLower = a.name.toLowerCase();
        break;
      }
    }
    return t.camera;
  }

  /// [t]'s camera at the view's size: its agent's world, `Field of View` ×
  /// `Field of View Scale` and clip planes.
  MirroredCamera _rttCamera(
    _RenderTexture t,
    LookFrame frame,
    Map<String, SceneAgent> agents,
  ) {
    final name = t.view!;
    double read(String key, double d) => switch (frame.valueOf(name, key)) {
      final num n => n.toDouble(),
      _ => d,
    };
    final agent = agents[t.viewLower]!;
    return MirroredCamera(
      agent.rotation,
      agent.position,
      fovDegrees: read('Field of View', 60) * read('Field of View Scale', 1),
      near: read('Clip Plane - Near', 0.25),
      far: read('Clip Plane - Far', 600),
      width: width,
      height: height,
    );
  }

  /// [t]'s main pass's picture into its target, as a scene's view resolves
  /// (display space, clamped).
  RenderPassPlan _rttResolve(_RenderTexture t) =>
      _pass(t.resolve, [Attachment(t.target)], null, [_resolve()]);
}
