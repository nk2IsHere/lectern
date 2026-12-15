part of 'runtime_frame_source.dart';

/// What a frame source over a replica that reads the sim's store reads of
/// it directly: the worlds of attached agents.
extension _StoreReads on RuntimeFrameSource {
  /// [l]'s entity, live in the bound slot of [s], or -1.
  int _entityOf(_LiveAgent l, SimStoreReader s) {
    if (l._entityAt != s.serial) {
      l
        .._entity = s.idOf(lowerName(l.name))
        .._entityAt = s.serial;
    }
    final id = l._entity, r = s.reader;
    return id >= 0 && r != null && r.slot >= 0 && r.isAlive(id) ? id : -1;
  }

  /// The world of attached agent [l] in scratch, as the sim made it with
  /// [AgentWorld.worldInto] into its entity's `Placement` of the bound slot.
  /// Returns false when its name has no live entity there or the entity is
  /// not attached.
  bool _storeWorld(_LiveAgent l) {
    final s = _store!;
    final id = _entityOf(l, s);
    if (id < 0) return false;
    final p = s.tables!.placement;
    if (!p.attached(id)) return false;
    final out = _worldScratch.storage;
    for (var k = 0; k < 16; k++) {
      out[k] = p.world(id, k);
    }
    l
      .._chain = _unknownChain
      .._attachedHeld = false;
    return true;
  }
}
