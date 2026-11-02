part of 'look_binding.dart';

/// One texture instance's render target: the camera view it holds and the
/// sets that sample it.
class _RenderTarget {
  _RenderTarget(this.keys);
  TextureRenderKeys keys;
  RenderTexture? texture;
  final draws = <_Draw>[];

  /// The camera agent as the scene names it, once found.
  String? camera;
}

/// A look's render-to-texture targets by `agent|stem` and the warnings it
/// gave about them.
class _RenderTargets {
  final byKey = <String, _RenderTarget>{};
  final warned = <String>{};
}

/// GameApp.exe's render-to-texture (traced 2026-10-23, docs/formats/visual.md
/// "Render to texture"): a texture instance whose `<stem> - Render Camera`
/// is set owns a RenderTexture (0x684fc0: +0x18 the Render Scene, +0x20 the
/// Render Camera, +0x28 the clear colour, +0x38 the size). Every frame, for
/// each scene the frame renders, the frame renderer walks that scene's
/// render textures (0x4852ed..0x485351, the list at scene +0x11c) and
/// renders each before the scene's own views (0x685150): the camera agent is
/// looked up by name in the Render Scene (0x498990), the target is Render
/// Size wide (clamped to 16..2048) and max(size / aspect, 1) high, where the
/// aspect is the camera's Aspect Ratio, or the window's when that is 0
/// (0x5f3960 → 0x489ae0), cleared to Render Clear Color, and the view is
/// appended to the render list like a main view (0x481860), so the camera's
/// Exclude Agents apply. The texture instance then samples it in place of
/// its texture. The FX Color plane stays the scene's (the active camera's
/// push, 0x5f3990): ORACLE, the render cameras' own FX Color changes no
/// pixel (nextTimeOn, 2026-10-23).
extension _RenderTextures on LookBinding {
  void _renderTextures(
    Scene scene, {
    required double aspect,
    required String? sceneName,
  }) {
    // The frame's targets from the texture instances' keys.
    final targets = _renderTargets.byKey;
    for (final t in targets.values) {
      t.draws.clear();
    }
    for (final o in _objects) {
      final look = frame.agent(o.look.agent);
      for (final d in o.draws) {
        final TextureRenderKeys? keys;
        if (identical(d.renderKeysOf, look)) {
          keys = d.renderKeys;
        } else {
          keys = d.renderKeys =
              look.textureRender(d.tt.diffuseTexture) ??
              look.textureRender(d.tt.diffuseFile);
          d.renderKeysOf = look;
        }
        if (keys == null) {
          if (d.renderTarget != null) _unbindTarget(d);
          continue;
        }
        final stem = _stemOf(d.tt.diffuseTexture ?? d.tt.diffuseFile!);
        final key = '${o.look.agent}|${stem.toLowerCase()}';
        final t = targets[key] ??= _RenderTarget(keys);
        if (t.keys != keys) {
          t
            ..keys = keys
            ..camera = null;
        }
        t.draws.add(d);
      }
    }
    targets.removeWhere((_, t) => t.draws.isEmpty);
    if (targets.isEmpty) return;
    shadows?.reserveViews(1 + targets.length);
    final screenW = _screenWidth, screenH = _screenHeight;
    // The frame's post passes are off for these views (frameOnlyPasses): no
    // glow chain, depth of field or SMAA on a render texture.
    final off = <CustomRenderPass>[?glow, ?dof, ...frameOnlyPasses];
    final wasOn = [for (final p in off) p.enabled];
    var drew = false;
    try {
      for (final t in targets.values) {
        // Only what a shown set samples is drawn: a hidden one samples
        // nothing, so the exe's render of it changes no pixel.
        if (!t.draws.any(_shown)) continue;
        if (!drew) {
          drew = true;
          for (final p in off) {
            p.enabled = false;
          }
        }
        _renderTarget(scene, t, aspect: aspect, sceneName: sceneName);
      }
    } finally {
      for (var i = 0; i < off.length; i++) {
        off[i].enabled = wasOn[i];
      }
      if (drew && screenW > 0 && screenH > 0) setScreen(screenW, screenH);
    }
  }

  static String _stemOf(String texture) {
    final file = texture.split(RegExp(r'[/\\]')).last;
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }

  static bool _shown(_Draw d) {
    if (d.prim?.visible == false) return false;
    for (Node? n = d.node; n != null; n = n.parent) {
      if (!n.visible) return false;
    }
    return true;
  }

  void _renderTarget(
    Scene scene,
    _RenderTarget t, {
    required double aspect,
    required String? sceneName,
  }) {
    final keys = t.keys;
    // The Render Scene must be one the frame renders: this look's scene is
    // the only one it can draw.
    if (keys.scene case final s?
        when sceneName != null && !namesAgent(s, sceneName)) {
      _warnOnce(
        'look: render texture of ${t.draws.first.agent} names scene '
        '$s, not $sceneName: not drawn',
      );
      return;
    }
    final camera = t.camera ??= _cameraNamed(keys.camera);
    final node = camera == null ? null : _nodes[camera.toLowerCase()];
    if (camera == null || node == null) {
      _warnOnce(
        'look: render texture of ${t.draws.first.agent}: no camera '
        '${keys.camera}',
      );
      return;
    }
    double num_(String key, double d) => switch (frame.valueOf(camera, key)) {
      final num n => n.toDouble(),
      _ => d,
    };
    final camAspect = num_('Aspect Ratio', 0);
    final width = keys.size.clamp(16, 2048);
    final height = math
        .max(width / (camAspect > 0 ? camAspect : aspect), 1.0)
        .toInt();
    final fov = num_('Field of View', 60) * num_('Field of View Scale', 1);
    final tc = telltaleCamera(node.globalTransform, fieldOfView: fov);
    final cam = PerspectiveCamera(
      position: tc.eye,
      target: tc.target,
      up: tc.up,
      // The exe's projection angle per degree (0x5f4320: × π/240, vertical).
      fovRadiansY: fov * math.pi / 240,
      fovNear: num_('Clip Plane - Near', 0.25),
      fovFar: num_('Clip Plane - Far', 600),
    );
    final rt = t.texture ??= RenderTexture(width: width, height: height);
    rt.resize(width, height);
    final size = ui.Size(width.toDouble(), height.toDouble());
    // The view's own look passes: its occlusion buffer at its size, its
    // camera's culling and exclusions; no depth of field (a main view's
    // post effect, the active camera's keys).
    setScreen(size.width, size.height);
    beforeRender(
      scene,
      viewProjection: cam.getViewTransform(size),
      cameraAgent: camera,
    );
    final recorder = ui.PictureRecorder();
    try {
      scene.renderViews(
        [RenderView(camera: cam, target: rt, clearColor: keys.clearColor)],
        ui.Canvas(recorder),
        region: ui.Offset.zero & size,
        pixelRatio: 1,
        keepTick: true,
      );
    } finally {
      recorder.endRecording().dispose();
      afterRender();
    }
    final tex = rt.texture;
    if (tex == null) return;
    for (final d in t.draws) {
      d.renderTarget = rt;
      d.material.parameters.setTexture(
        'diffuse_map',
        tex,
        sampler: d.diffuseSampler,
      );
    }
  }

  /// The scene agent [value] (a name or Symbol hex) names, as this look
  /// knows it.
  String? _cameraNamed(String value) {
    if (_nodes.containsKey(value.toLowerCase())) return value;
    for (final n in _nodes.keys) {
      if (namesAgent(value, n)) return n;
    }
    return null;
  }

  /// A set that sampled a render target goes back to its own texture.
  void _unbindTarget(_Draw d) {
    d.renderTarget = null;
    // _showTexture binds what the set draws now on its next change.
    d.shownTexture = '\u0000';
    _showTexture(d, d.lookTexture ?? d.overrideTexture);
  }

  void _warnOnce(String message) {
    if (_renderTargets.warned.add(message)) warn?.call(message);
  }
}
