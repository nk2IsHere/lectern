part of 'mesh_draws.dart';

/// [meshDrawsOf]'s draws in [_gathered], valid until the next call.
List<MeshDraw> _gather(BuildFrame f, Iterable<SceneAgent> agents, bool shadow) {
  final assets = f.builder.assets;
  // Gathered in a kept list, then copied once at its length: the frame's
  // draws are its own list (consumers keep it), and a list grown from empty
  // made every size up to it (perf).
  final out = _gathered..clear();
  final caches = _cachesOf(f);
  final rigs = caches.rigs;
  if (!identical(rigs._f, f)) rigs.begin(f);
  final every = f.everyAgent;
  final memo = f.memory.agentMemo[_meshDrawsSlot] ??= {};
  for (final a in agents) {
    if ((!a.visible && !every) || a.meshes.isEmpty) continue;
    final keys = _agentKeysIn(memo, a);
    keys.materialCasts ??= _materialCasts(assets, a, keys);
    final rig = rigs.rigOf(keys.rig);
    final byStem = keys._batches[shadow ? 1 : 0];
    // Into scratch: the draws take the agent's kept copy below.
    final viewWorld = viewWorldOf(a, _viewScratch);
    // The union of its meshes' boxes, kept while its mesh list holds.
    final stems = a.meshes;
    final List<double>? union;
    if (keys._unionOf case final had? when _sameStems(had, stems)) {
      union = keys._union;
    } else {
      union = keys._union = assets.unionBox(stems);
      keys._unionOf = List.of(stems);
    }
    // Whether the agent moved (its world or view matrix, bit for bit) since
    // its draws were placed: checked once per agent, not per draw.
    if (!_sameBits(keys._placedWorld, a.world) ||
        !_sameBits(keys._placedView, viewWorld)) {
      keys
        .._placedWorld = _copyOf(keys._placedWorld, a.world)
        .._placedView = _copyOf(keys._placedView, viewWorld)
        .._placed += 1;
    }
    final meshes = a.meshes;
    for (var si = 0; si < meshes.length; si++) {
      final stem = meshes[si];
      if (keys.hidden(stem) && !every) continue;
      final mb = byStem.containsKey(stem)
          ? byStem[stem]
          : byStem[stem] = _meshBatches(assets, a, keys, stem, shadow);
      if (mb == null) continue;
      final lm = mb.lightmap;
      final batches = mb.batches;
      for (var bi = 0; bi < batches.length; bi++) {
        final b = batches[bi];
        if (b.warning case final w?) {
          f.context.warnings.add(w);
          continue;
        }
        if (a.textures case final swaps?
            when !every && _swapHidden(b.material!.compiled, swaps)) {
          continue;
        }
        final had = mb.draws[b.index];
        final d =
            had ??
            (MeshDraw._(
              a,
              stem,
              mb.mesh,
              b.index,
              b.kind,
              b.material!.compiled,
              b.material!.chain,
              b.material!.look,
              lm,
              lm == null ? null : _atlas(f, lm.page),
              mb.box,
              mb,
            ).._agent = keys);
        mb.draws[b.index] = d;
        d
          ..agent = a
          ..cinRig = rig
          ..viewBox = union ?? mb.box;
        // The spheres again only when the agent moved since the draw was
        // last placed: most agents stand still.
        if (d._placedAt != keys._placed || had == null) {
          placeSphere(d.sphere, mb.spheres[b.index], a.world);
          d
            ..viewSphere = identical(viewWorld, a.world)
                ? d.sphere
                : placeSphere(d._viewSphere, mb.spheres[b.index], viewWorld)
            .._placedAt = keys._placed;
        }
        d.viewWorld = identical(viewWorld, a.world)
            ? viewWorld
            : keys._placedView!;
        out.add(d);
      }
    }
  }
  return out;
}

final _viewScratch = Float32List(16);

/// [meshDrawsOf]'s draws while gathered.
final _gathered = KeptList<MeshDraw>();

/// [now] copied into [into] (made when null or of another length).
Float32List _copyOf(Float32List? into, Float32List now) =>
    (into != null && into.length == now.length ? into : Float32List(now.length))
      ..setAll(0, now);
