part of 'engine.dart';

extension _ChoreEvents on ChoreEngine {
  /// Voice, sound and snapshot resource events.
  ///
  /// A LanguageRes's window is its Subtitle's (the Subtitle periodic,
  /// 0x6d9fe0): it starts when the resource controller's contribution rises
  /// above 0 and ends when it falls to 0 again (or the chore stops); its time
  /// plays no part, so a `Time` track that runs back while the contribution
  /// holds starts nothing.
  ///
  /// Sound and snapshot resources follow the exe's block watcher (0x7b1650),
  /// as the audio bridge does: a channel starts when the chore's time enters
  /// one of the resource's `mBlocks` with the chore's contribution above 0,
  /// once per block, and is stopped when the time is back before that block,
  /// when the chore is paused outside it, or (a snapshot) past its end, or
  /// when the chore stops. Neither the resource's own time nor its
  /// contribution start anything: Ep101 `env_townFairHall_cs_kickedOut_1`'s
  /// cut 2 keys `WLA_HallCrowd_applause_4`'s `Time` from 1 back to 0 and its
  /// contribution from 1 to 0 between its two blocks, and the old rule
  /// (restart when the resource time falls) restarted it every frame for
  /// 38 s. A chore played backwards (ControllerSetTimeScale −1: the bow draw
  /// released early, WeaponRanged's AttackRelease) runs back through the
  /// block it is in without entering it.
  void _emitEvents() {
    final seen = _seen..clear();
    void walk(ChoreInst root, ChoreInst ci) {
      // Indexed loops rather than ci.bindings' expand iterator (perf).
      for (var i = 0; i < ci.agents.length; i++) {
        final bs = ci.agents[i].bindings;
        for (var bi = 0; bi < bs.length; bi++) {
          final b = bs[bi];
          // A nested chore is watched once its resource in the parent has
          // been updated (the bridge's rule, harness 2026-10-24).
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
    for (final b in ended) {
      _end(b, _active[b]!.$1);
      _active.remove(b);
    }
    ended.clear();
    for (final b in _triggered.keys) {
      if (!seen.contains(b)) ended.add(b);
    }
    for (final b in ended) {
      _stopBlocks(b);
    }
  }

  /// One frame of the block watcher (0x7b1650) for sound resource [b] of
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
