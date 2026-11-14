part of 'frame_runner.dart';

/// A draw's target textures, its vertex stage's then its pixel stage's in
/// binding order (a plan's draws are not changed once made).
List<TargetTexture> _targetTexturesOf(DrawPlan d) => [
  for (final res in [d.vertexResources, d.pixelResources])
    for (final t in res.textures.values)
      if (t is TargetTexture) t,
];

/// The targets each dispatch reads, by dispatch.
final _dispatchReads = Expando<List<String>>('dispatch target reads');

/// Which depth attachments a frame need not write back. On Metal's tiles a
/// stored attachment is written out to memory at the end of each pass; the
/// scene depth and the back buffer's depth are full-window D32S8 targets
/// (about 36 MB each at 3600 × 2025) whose last pass in a frame stored them
/// for nothing: no later pass reads them, and the next frame clears them
/// before any read. Dropping that store changes no pixel.
extension _RunnerStores on FrameRunner {
  /// The render passes of [plan] whose depth target needs no store: no
  /// later pass of the plan reads or attaches it, and the plan's first use
  /// of it clears its depth and stencil (so no next frame of the same
  /// passes reads what this one leaves). Empty with [keepStores].
  Set<RenderPassPlan> _depthUnstored(FramePlan plan) {
    final dropped = HashSet<RenderPassPlan>.identity();
    if (keepStores) return dropped;
    final later = <String>{};
    final lastUse = <String, RenderPassPlan>{};
    // Each target's first use in the plan, and whether that use clears it.
    final firstClears = <String, bool>{};
    final passes = plan.passes;
    final used = <String>{};
    for (var i = passes.length - 1; i >= 0; i--) {
      used.clear();
      switch (passes[i]) {
        case final RenderPassPlan r:
          for (final c in r.colors) {
            used.add(c.target);
          }
          for (final d in r.allDraws) {
            // Element by element: addAll took an iterator per draw.
            final reads = _targetsRead(d);
            for (var k = 0; k < reads.length; k++) {
              used.add(reads[k]);
            }
          }
          final d = r.depth;
          if (d != null) {
            if (!later.contains(d.target) && !lastUse.containsKey(d.target)) {
              lastUse[d.target] = r;
            }
            firstClears[d.target] =
                d.clearDepth != null &&
                d.clearStencil != null &&
                !used.contains(d.target);
            used.add(d.target);
          }
          for (final t in used) {
            if (t != d?.target) firstClears[t] = false;
          }
        case final DispatchPlan c:
          // Read once per dispatch (a kept one is the same object from
          // frame to frame): two map walks per dispatch were a frame's
          // garbage (perf).
          final reads = _dispatchReads[c] ??= [
            for (final t in c.resources.textures.values)
              if (t is TargetTexture) t.target,
            for (final s in c.resources.storage.values)
              if (s is ImageRef) s.target,
          ];
          for (var k = 0; k < reads.length; k++) {
            used.add(reads[k]);
          }
          for (final t in used) {
            firstClears[t] = false;
          }
      }
      later.addAll(used);
    }
    for (final MapEntry(key: t, value: r) in lastUse.entries) {
      if (firstClears[t] ?? false) dropped.add(r);
    }
    return dropped;
  }

  /// The targets draw [d] samples, kept with the draw (a plan's draws are
  /// not changed once made).
  List<String> _targetsRead(DrawPlan d) {
    final cache = _cacheOf(d);
    return cache.reads ??= [for (final t in _targetTexturesOf(d)) t.target];
  }
}
