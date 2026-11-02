// The frame's other hosts: the UI and other 3D scenes applied and ordered,
// the final anti-aliasing's scenes, the hosts' look pre-apply and the cursor
// textures.
part of 'session.dart';

extension _SessionApply on Session {
  ui.Image? _cursorImage(String stem) {
    if (_cursorImages.containsKey(stem)) return _cursorImages[stem];
    if (_cursorLoading.add(stem)) {
      () async {
        ui.Image? image;
        final f = File('${_args.slice}/textures/$stem.png');
        if (f.existsSync()) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          image = (await codec.getNextFrame()).image;
        } else {
          _uiNote('cursor texture $stem: not in the slice');
        }
        _cursorImages[stem] = image;
      }();
    }
    return null;
  }

  /// Applies each active UI host and each other drawn 3D host (its binding
  /// and look, its own camera) and orders the draws as the exe's frame loop
  /// does (by Scene Render Layer, then render priority, then activation;
  /// hidden scenes are skipped; see formats/telltale/engine-api/scenes.md,
  /// "Drawing").
  void _applyUi() {
    final rt = runtime;
    final draws = <(int, int, int, Scene, Camera, LookBinding?)>[];
    final over = {for (final h in _over3d) h.sceneFile.toLowerCase(): h};
    for (final (i, sc) in view.active.indexed) {
      final o = over[sc.name.toLowerCase()];
      final h = o ?? _ui[sc.name.toLowerCase()];
      if (h == null || sc.hidden) continue;
      h.binding.apply(
        rt.states,
        (agent, key) => rt.properties(agent)[key],
        viewAgents: view.propertyAgents,
        propertyAgents: [
          ...view.visibilityChanged,
          if (!h.applied) ...h.binding.agentNames,
        ],
        versionOf: (agent) => propertyVersion(rt, agent),
      );
      h.applied = true;
      h.syncRuntimeAgents(view, _args.slice);
      h.applyTextures(view);
      final view0 = view.cameras[sc.name.toLowerCase()];
      if (view0 == null) {
        _uiNote('${sc.name}: no camera');
        continue;
      }
      final camera = sceneCamera(h.binding, view0);
      if (camera == null) {
        _uiNote('${sc.name}: camera ${view0.agent} has no node');
        continue;
      }
      h.binding.faceCamera(camera);
      h.look
        ?..renderQuality = view.renderQuality
        ..update(activeCamera: view0.agent, dt: _dt, camera: camera);
      if (o != null) o.particles.apply(camera);
      h.worldText.apply(camera: camera);
      final layer = sceneRenderLayer(view.slice, sc.name);
      draws.add((layer, sc.renderPriority, i, h.scene, camera, o?.look));
    }
    draws.sort((a, b) {
      final l = a.$1.compareTo(b.$1);
      if (l != 0) return l;
      final p = a.$2.compareTo(b.$2);
      return p != 0 ? p : a.$3.compareTo(b.$3);
    });
    _uiDraws = [for (final d in draws) (d.$4, d.$5, d.$6)];
  }

  /// The frame's final anti-aliasing (see formats/telltale/visual/post.md,
  /// "Anti-aliasing"): the game's choice (SMAA at the top render
  /// quality level with the prefs' "FX anti-aliasing" on, FXAA below it,
  /// none with it off) or `--aa`. The exe runs it once, on the back buffer,
  /// after the last scene of the first unbroken run (in draw order) of
  /// scenes that take it (a scene runs it when the next one does not take
  /// it), so the scenes drawn after it (the UI) are not
  /// anti-aliased. Our scenes draw as separate layers, so each scene of
  /// that run gets the pass on its own layer.
  void _assignAntiAliasing(bool shownHasCamera) {
    final mode = switch (_args.aa) {
      'smaa' => FinalAntiAliasing.smaa,
      'fxaa' => FinalAntiAliasing.fxaa,
      'off' => FinalAntiAliasing.none,
      _ => view.antiAliasing,
    };
    final cur = hosts.current;
    final byScene = {
      for (final h in [..._over3d, ..._ui.values]) h.scene: h,
    };
    // Draw order: the shown 3D scene, then the UI and other 3D scenes in
    // the exe's order.
    final drawn = <(SceneHost, bool)>[
      if (cur != null && drawScene) (cur, shownHasCamera),
      for (final (scene, _, _) in _uiDraws)
        if (byScene[scene] case final h?) (h, true),
    ];
    final takers = <SceneHost>{};
    for (final (h, hasCamera) in drawn) {
      if (h.takesAntiAliasing(hasCamera: hasCamera)) {
        takers.add(h);
      } else if (takers.isNotEmpty) {
        break;
      }
    }
    for (final h in [?cur, ..._over3d, ..._ui.values]) {
      h.setAntiAliasing(takers.contains(h) ? mode : FinalAntiAliasing.none);
    }
  }

  /// A preloaded 3D host not shown yet does part of its look's first update
  /// each frame ([LookBinding.preApply], within [_preApplyBudget]), so the
  /// frame that shows it applies only what changed since.
  void _preApplyHosts() {
    for (final h in hosts.all) {
      if (h.applied || identical(h, hosts.current)) continue;
      final l = h.look;
      if (l == null || l.preApplied) continue;
      l.preApply(Session._preApplyBudget);
      return;
    }
  }
}
