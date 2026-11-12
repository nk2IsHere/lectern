part of 's2_frame_runner.dart';

/// A pulled pass's rows' part as one frame made it (the own-renderer design,
/// R0c: the runner keeps its tables while the rows hold): the instance,
/// box and material bytes, each object row's block as bound, the buckets
/// with their instances and clusters, the rows left to records and why, and
/// the camera block. Made again when the reader's rows change.
final class _KeptRows {
  _KeptRows._(
    this.plans,
    this.instances,
    this.boxes,
    this.materials,
    this.materialAt,
    this.objectSources,
    this.buckets,
    this.rest,
    this.why,
    this.indexCounts,
    this.instanceCount,
    this.camera,
  );

  /// [f]'s state after the rows of [plans] were added.
  factory _KeptRows.of(
    _PulledFrame f,
    List<S2DrawPlan> plans,
    Map<Object, _PulledBucket> buckets,
    List<S2DrawPlan> rest,
    Map<String, int> why,
    int instanceCount,
    Uint8List? camera,
  ) => _KeptRows._(
    plans,
    Uint8List.fromList(f.instances.bytes.sublist(0, f.instances.length)),
    Uint8List.fromList(f.boxes.bytes.sublist(0, f.boxes.length)),
    Uint8List.fromList(f.materials.bytes.sublist(0, f.materials.length)),
    Map.of(f.materialAt),
    List.of(f.objectSources),
    [
      for (final MapEntry(:key, value: b) in buckets.entries)
        (key, b, List.of(b.instances), b.clusters),
    ],
    List.of(rest),
    Map.of(why),
    List.of(f.indexCounts),
    instanceCount,
    camera,
  );

  final List<S2DrawPlan> plans;
  final Uint8List instances, boxes, materials;
  final Map<Uint8List, int> materialAt;
  final List<Uint8List> objectSources;
  final List<(Object, _PulledBucket, List<int>, int)> buckets;
  final List<S2DrawPlan> rest;
  final Map<String, int> why;
  final List<int> indexCounts;
  final int instanceCount;
  final Uint8List? camera;

  /// Puts the kept part into [f] and the frame's lists, the objects' bytes
  /// read again ([frameBlocks]: this frame's roles).
  void restore(
    _PulledFrame f,
    Map<Object, _PulledBucket> into,
    List<S2DrawPlan> restInto,
    Map<String, int> whyInto,
    List<int> indexCountsInto,
    Map<Uint8List, Uint8List> frameBlocks,
  ) {
    f.instances.add(instances);
    if (boxes.isNotEmpty) f.boxes.add(boxes);
    f.materials.add(materials);
    f.materialAt.addAll(materialAt);
    for (final source in objectSources) {
      final ob = source.isEmpty ? frameBlocks[source] ?? source : source;
      final i = f.objects.length ~/ objectRow.stride;
      f.objectAt[ob] ??= i;
      f.objectSources.add(source);
      f.objects.add(ob, ob.length.clamp(0, objectRow.stride));
      while (f.objects.length % objectRow.stride != 0) {
        f.objects.add(Uint8List(16));
      }
    }
    // Fresh buckets each frame: their cluster counts are scaled per pass.
    for (final (key, b, instances, clusters) in buckets) {
      into[key] = _PulledBucket(b.first, b.scene, b.pool, b.arrays, b.index)
        ..instances.addAll(instances)
        ..clusters = clusters;
    }
    restInto.addAll(rest);
    whyInto.addAll(why);
    indexCountsInto.addAll(indexCounts);
  }
}
