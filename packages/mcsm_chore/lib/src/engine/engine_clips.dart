// Clips by agent, and the relativeNode velocity mixer.
part of 'engine.dart';

/// Whether the chore of [ai] does not move its agent.
bool _keptStill(ChoreAgentInst ai) {
  final i = ai.inst;
  return i.dropsMovers || (i.staysPut?.call(ai.sceneAgent) ?? false);
}

extension ChoreEngineClips on ChoreEngine {
  Clip? _clip(String stem, String anm) {
    if (slice.closeCount != _clipsAt) _forgetClips();
    final m = _clips[stem] ??= {};
    final hit = m[anm];
    if (hit != null || m.containsKey(anm)) return hit;
    return m[anm] = _loadClip(stem, anm);
  }

  /// [b]'s animation clip for skeleton [stem] ([_clip]), kept on [b] while
  /// its stem and the slice's scene closes are the same.
  Clip? _bindingClip(ResourceBinding b, String stem) {
    if (b.clipAt == _clipsAt &&
        slice.closeCount == _clipsAt &&
        b.clipStem == stem) {
      return b.clip;
    }
    final c = _clip(stem, b.resource.file!);
    b
      ..clip = c
      ..clipStem = stem
      ..clipAt = _clipsAt;
    return c;
  }

  // alloc-cold: once per (skeleton, clip), then cached by [_clip].
  Clip? _loadClip(String stem, String anm) {
    final c = slice.clip(stem, anm);
    if (slice.retargetGaps['$stem/${lowerName(anm)}'] case final n?) {
      problems.add('clip $anm for $stem lacks $n bones (another rig\'s copy)');
    }
    return c;
  }

  // alloc-cold: once per scene close.
  void _forgetClips() {
    _clipsAt = slice.closeCount;
    _clips.clear();
    _propClips.clear();
  }

  Clip? _propClip(String anm) {
    if (slice.closeCount != _clipsAt) _forgetClips();
    final hit = _propClips[anm];
    if (hit != null || _propClips.containsKey(anm)) return hit;
    return _propClips[anm] = slice.propClip(anm);
  }

  Clip? _clipFor(String agent, String anm) {
    final stem = slice.agent(agent)?.skeleton;
    return stem != null ? _clip(stem, anm) : _propClip(anm);
  }

  /// [ai]'s relativeNode mixer, weights taken under [root] as if
  /// its contribution were 1; nested chores enter under their resource.
  MixParts<JointValue>? _relativeMix(ChoreAgentInst ai, Controller root) {
    double weight(Controller c) {
      var w = 1.0;
      for (Controller? k = c; k != null && !identical(k, root); k = k.parent) {
        w *= k.ownContribution;
      }
      return w;
    }

    final out = <MixEntry<JointValue>>[];
    final agentDrops = ai.agent.flags & 1 != 0 || _keptStill(ai);
    final stem = slice.agent(ai.sceneAgent)?.skeleton;
    for (final b in ai.bindings) {
      final r = b.resource;
      if (agentDrops || r.flags & 1 != 0) continue;
      final w = weight(b.controller);
      if (w < 1e-5) continue;
      void add(Control c) {
        if (c.disabled || c.kind != _kindMover) return;
        if (!ChoreEngine._isRelativeNode(c) && r.flags & 0x20000 == 0) return;
        final v = c.transformAt(b.time);
        if (v == null) return;
        out.add(
          jointEntry(
            ChoreEngine._joint(v),
            priority: b.controller.priority,
            weight: w,
            additiveMix: b.additiveMix,
            additive: c.additive,
          ),
        );
      }

      if (r.kind == ResourceKind.animation && r.file != null) {
        final clip = stem != null ? _clip(stem, r.file!) : _propClip(r.file!);
        clip?.movers.forEach(add);
      }
      r.controls.values.forEach(add);
      if (b.nested case final n?) {
        for (final nai in n.agents) {
          final p = _relativeMix(nai, root);
          if (p == null) continue;
          addJointEntriesTo(
            p,
            out,
            priority: b.controller.priority,
            additiveMix: b.additiveMix,
          );
        }
      }
    }
    return out.isEmpty ? null : mixJointParts(out, const JointOps());
  }
}
