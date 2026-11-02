// The pipeline warm-up a look runs before its scene is shown.
part of 'look_binding.dart';

extension LookBindingPrewarm on LookBinding {
  /// Builds every render pipeline [scene] (this look's) can draw with
  /// before it is shown: the cost lands at the scene switch, under the
  /// game's black-out, where S1 pays its loading (INFERRED: a D3D9 game
  /// creates its shaders when it loads their resources; not traced). Metal compiles a shader library the first
  /// time a pipeline uses it and a pipeline state the first time a draw
  /// uses it, each blocking the UI thread (tens to hundreds of ms on a cold
  /// shader cache): one offscreen frame, thrown away (flutter_scene P6),
  /// draws every item wherever it is, the shadow maps and occlusion buffer,
  /// the glow mask, and each TtMesh set also in the variants its alpha mode
  /// may switch it to (opaque, blend, blend with depth write, add), once
  /// per vertex shader and culling. Nothing it draws reaches a shown frame:
  /// its region is smaller than any view, so no paced frame re-presents it.
  Future<void> prewarm(
    Scene scene, {
    double width = 0,
    double height = 0,
  }) async {
    final byMaterial = Map<Material, _Draw>.identity();
    for (final o in _objects) {
      for (final d in o.draws) {
        byMaterial[d.material] = d;
      }
    }
    final protos = <(String, bool), PreprocessedMaterial>{};
    for (final d in byMaterial.values) {
      for (final asset in _ttAssets) {
        final k = (asset, d.material.doubleSided);
        if (asset == d.asset || protos.containsKey(k)) continue;
        protos[k] = await _warmPrototype(asset, d.material.doubleSided);
      }
    }
    final seen = <(Object, String, bool, String)>{};
    Iterable<Material> alternates(RenderItem item, Material material) sync* {
      final d = byMaterial[material];
      if (d == null) return;
      final g = item.geometry;
      for (final asset in _ttAssets) {
        if (asset == d.asset) continue;
        final sided = d.material.doubleSided;
        // ignore: invalid_use_of_internal_member
        final variant = g.materialVertexVariant;
        if (!seen.add((g.vertexShader, variant, sided, asset))) {
          continue;
        }
        yield protos[(asset, sided)]!;
      }
    }

    // A scene whose every item draws through pipelines an earlier warm-up
    // built (the same vertex stage, variant, culling, and fragment shader;
    // a TtMesh draw's alternates go with its vertex stage) has nothing to
    // build: its warm-up frame would only encode (perf: tens of ms at each
    // scene switch, the recap's Ep101 copies sharing their materials).
    scene.update(0.0);
    (Object, Object?, bool, Object, bool, bool) keyOf(RenderItem it) => (
      it.geometry.vertexShader,
      // ignore: invalid_use_of_internal_member
      it.geometry.materialVertexVariant,
      it.material.doubleSided,
      byMaterial.containsKey(it.material)
          ? _ttAssets
          : it.material.fragmentShader,
      it.material.isOpaque(),
      it.instanceTransforms != null,
    );
    final keys = {for (final it in scene.renderScene.items) keyOf(it)};
    final camera = PerspectiveCamera();
    final size = ui.Size(width > 0 ? width : 1280, height > 0 ? height : 720);
    // The occlusion buffer's targets come with the first render size.
    if (_screenWidth <= 0) setScreen(size.width, size.height);
    if (keys.isNotEmpty && _warmedKeys.containsAll(keys)) return;
    // FX_PostColor runs once the scene's first update gives it a pass.
    final post = postColor;
    final postWas = post?.warm();
    final dofWas = dof?.warm();
    PipelineWarm.alternates = alternates;
    try {
      await scene.warmUp(
        [RenderView(camera: camera)],
        includeOffscreen: true,
        beforeRender: () {
          // Only the items with pipelines no warm-up built yet draw (the
          // frame's update refreshed the items; the next one restores them).
          for (final it in scene.renderScene.items) {
            if (_warmedKeys.contains(keyOf(it))) it.primitiveVisible = false;
          }
          shadows?.render(
            scene,
            viewProjection: camera.getViewTransform(size),
            cullToView: false,
          );
        },
      );
    } finally {
      PipelineWarm.alternates = null;
      if (post != null && postWas == false) post.enabled = false;
      if (dofWas == false) dof!.enabled = false;
    }
    _warmedKeys.addAll(keys);
  }

  /// The pipeline keys warm-ups built so far (every look's).
  static final _warmedKeys = <(Object, Object?, bool, Object, bool, bool)>{};

  static final _ttAssets = [
    for (final (blend, additive, depthWrite) in const [
      (false, false, false),
      (true, false, false),
      (true, false, true),
      (true, true, false),
    ])
      ttMeshMaterialAsset(
        blend: blend,
        additive: additive,
        depthWrite: depthWrite,
      ),
  ];

  /// A TtMesh material per variant and culling, shared by every look: only
  /// its shaders and states matter to a pipeline.
  static final _prototypes = <(String, bool), Future<PreprocessedMaterial>>{};
  static Future<PreprocessedMaterial> _warmPrototype(
    String asset,
    bool doubleSided,
  ) => _prototypes[(asset, doubleSided)] ??= () async {
    final m = await loadTtMaterial(
      blend: asset != ttMeshMaterialAsset(blend: false),
      additive: asset == ttMeshMaterialAsset(blend: true, additive: true),
      depthWrite: asset == ttMeshMaterialAsset(blend: true, depthWrite: true),
    );
    m.doubleSided = doubleSided;
    return m;
  }();
}
