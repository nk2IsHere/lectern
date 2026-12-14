part of 'engine.dart';

extension _ChoreEvents on ChoreEngine {
  /// Voice, sound and snapshot resource events.
  ///
  /// A LanguageRes's window is its Subtitle's: it starts when the resource
  /// controller's contribution rises above 0 and ends when it falls to 0
  /// again (or the chore stops); its time plays no part.
  ///
  /// Sound and snapshot resources follow the exe's block watcher, as the
  /// audio bridge does: a channel starts once per block of `mBlocks` the
  /// chore's time enters with a live contribution, and stops when the time
  /// leaves it backwards, on a pause outside it, past a snapshot's end or at
  /// the chore's stop (see formats/telltale/sound-runtime.md, "The block
  /// watcher").
  void _emitEvents() {
    final seen = _seen..clear();
    void walk(ChoreInst root, ChoreInst ci) {
      // Indexed loops rather than ci.bindings' expand iterator (perf).
      for (var i = 0; i < ci.agents.length; i++) {
        final bs = ci.agents[i].bindings;
        for (var bi = 0; bi < bs.length; bi++) {
          final b = bs[bi];
          // A nested chore is watched once its resource in the parent has
          // been updated (the bridge's rule; see
          // formats/telltale/sound-runtime.md, "When a chore's sounds first
          // start").
          if (b.nested case final n? when b.updated) walk(root, n);
          final k = b.resource.kind;
          if (k == ResourceKind.languageRes) {
            seen.add(b);
            final on = b.contribution > 0;
            final prev = _active[b];
            if (prev != null && !on) {
              _end(b, prev.$1);
              _active.remove(b);
            } else if (on && prev == null) {
              _start(b, ci, root);
              _active[b] = (root, b.time);
            }
          } else if (k == ResourceKind.soundEvent ||
              k == ResourceKind.soundSnapshot) {
            if (!b.resource.enabled) continue;
            seen.add(b);
            _watchBlocks(b, ci, root, k == ResourceKind.soundSnapshot);
          }
        }
      }
    }

    for (final r in _roots) {
      walk(r, r);
    }
    final ended = _ended..clear();
    for (final b in _active.keys) {
      if (!seen.contains(b)) ended.add(b);
    }
    for (var i = 0; i < ended.length; i++) {
      final b = ended[i];
      _end(b, _active[b]!.$1);
      _active.remove(b);
    }
    ended.clear();
    for (final b in _triggered.keys) {
      if (!seen.contains(b)) ended.add(b);
    }
    for (var i = 0; i < ended.length; i++) {
      _stopBlocks(ended[i]);
    }
  }

  /// One frame of the block watcher for sound resource [b] of
  /// chore instance [ci] (the bridge's `_updateChoreSounds`).
  void _watchBlocks(
    ResourceBinding b,
    ChoreInst ci,
    ChoreInst root,
    bool snapshot,
  ) {
    final c = ci.controller;
    if (!b.controller.active) {
      _stopBlocks(b);
      return;
    }
    // At a bound scene time scale ≤ 0.01 the watcher does nothing.
    if (c.sceneScale <= 0.01) return;
    final t = c.time;
    final blocks = b.resource.blocks;
    var on = _triggered[b];
    for (var i = 0; i < blocks.length; i++) {
      final (s, e) = blocks[i];
      if (s <= t && t < e && c.contribution > 0) {
        if (on == null || !on.contains(i)) {
          (on ??= _triggered[b] = <int>{}).add(i);
          _start(b, ci, root);
        }
      } else if (on != null &&
          on.contains(i) &&
          (s > t || c.paused || (snapshot && t > e))) {
        on.remove(i);
        _end(b, root);
      }
    }
    if (on != null && on.isEmpty) _triggered.remove(b);
  }

  /// [b]'s started blocks all end (its chore stopped or let it go).
  void _stopBlocks(ResourceBinding b) {
    final on = _triggered.remove(b);
    if (on == null) return;
    final root = ChoreEngine._rootOf(b.agentInst.inst);
    for (var i = 0; i < on.length; i++) {
      _end(b, root);
    }
  }

  void _start(ResourceBinding b, ChoreInst ci, ChoreInst root) => _events.add(
    ResourceStarted(
      b,
      ci.data.name,
      b.agentInst.sceneAgent,
      b.resource.nameCrc,
      b.resource.kind,
      root.controller.time,
      b.time,
    ),
  );

  void _end(ResourceBinding b, ChoreInst root) => _events.add(
    ResourceEnded(
      b,
      b.agentInst.inst.data.name,
      b.agentInst.sceneAgent,
      b.resource.nameCrc,
      b.resource.kind,
      root.controller.time,
      b.time,
    ),
  );
}
