part of 'tt_frame_builder.dart';

/// S1's draws kept from frame to frame through the keep S2's full-screen
/// draws use ([DrawKeep]): a draw whose shape (programs, geometry, state,
/// viewport, textures and samplers) and blocks are last frame's at the same
/// place is last frame's object, a block that changes bound through a role
/// of the place (its bytes the plan's frame blocks). The plan codec then
/// names the draw by id and the runner keeps its pipeline and vertex
/// sources (frame_runner.dart's setup cache). A mesh draw's place is its
/// label, so a draw sorted elsewhere in its pass keeps; particles and texts
/// in a pass of meshes change every frame and are left as made.
extension _TtKept on TtFrameBuilder {
  void _keepDraws(
    List<PassPlan> passes,
    Map<Uint8List, Uint8List> frameBlocks,
  ) {
    final passCount = _keptPassCount..clear();
    for (var pi = 0; pi < passes.length; pi++) {
      final p = passes[pi];
      if (p is! RenderPassPlan) continue;
      // A layer's shadow passes take the shown scene's names: counted.
      final k = passCount[p.name] = (passCount[p.name] ?? 0) + 1;
      final draws = p.draws;
      if (_screenOnly(draws)) {
        // alloc: once per pass name
        final key = _screenKeys[p.name] ??= [];
        while (key.length < k) {
          // alloc: once per pass name and occurrence
          key.add('${p.name}#${key.length + 1}');
        }
        for (var i = 0; i < draws.length; i++) {
          draws[i] = _keep.kept(key[k - 1], i, draws[i], frameBlocks);
        }
        continue;
      }
      // alloc: once per pass name
      final occurrences = _placeKeys[p.name] ??= [];
      while (occurrences.length < k) {
        // alloc: once per pass name and occurrence
        occurrences.add(HashMap());
      }
      final byLabel = occurrences[k - 1];
      final seen = _keptLabelCount..clear();
      for (var i = 0; i < draws.length; i++) {
        final d = draws[i];
        if (d.geometry is! DrawMeshGeometry) continue;
        final n = seen[d.label] = (seen[d.label] ?? 0) + 1;
        // alloc: once per label
        final places = byLabel[d.label] ??= [];
        while (places.length < n) {
          // alloc: once per place
          places.add('${p.name}#$k|${d.label}#${places.length + 1}');
        }
        draws[i] = _keep.kept(places[n - 1], 0, d, frameBlocks);
      }
    }
  }

  static bool _screenOnly(List<DrawPlan> draws) {
    for (var i = 0; i < draws.length; i++) {
      if (draws[i].geometry is DrawMeshGeometry) return false;
    }
    return true;
  }
}
