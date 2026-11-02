// Characters' base layers: the WalkAnimator's idle, face and eyes chores
// or clips.
part of 'runtime.dart';

extension RuntimeBaseLayers on Runtime {
  void startBaseLayers() {
    for (final a in slice.agents) {
      startBaseLayersFor(a);
    }
  }

  /// [a]'s base layers (a character only): the chores started. [priorities]
  /// overrides the priority per key (the game session's, after
  /// `WalkAnimatorUsePrioritiesVer2`); [started] sees each one.
  List<ChoreHandle> startBaseLayersFor(
    SliceAgent a, {
    Map<String, int> priorities = const {},
    void Function(String key, ChoreHandle h)? started,
  }) {
    final startedHandles = <ChoreHandle>[];
    if (a.kind != 'character') return startedHandles;
    for (final k in Runtime.baseLayerKeys) {
      final h = startBaseLayer(
        a.name,
        k,
        slice.agentValueOf(a, k),
        priority: priorities[k],
        remap: Runtime.walkAnimatorRemap(
          a.name,
          slice.agentValueOf(a, 'Idle Agent Remap'),
        ),
      );
      if (h == null) continue;
      startedHandles.add(h);
      started?.call(k, h);
    }
    return startedHandles;
  }

  /// One WalkAnimator base layer of [agent] for [key] (`Walk Animation -
  /// Idle`, `- Idle Face` or `- Eyes`) from its AnimOrChore [value]: its
  /// animation's clip looping on [agent] ([startBaseClip]), else the chore
  /// looping at the key's priority with the WalkAnimator's [remap]
  /// ([walkAnimatorRemap]; default `default` → [agent] only), or null.
  /// [priority] overrides the key's (both kinds).
  ChoreHandle? startBaseLayer(
    String agent,
    String key,
    Object? value, {
    int? priority,
    Map<String, String>? remap,
  }) {
    switch (value) {
      case {'mhAnim': {'file': final String f}} when f.isNotEmpty:
        return startBaseClip(
          agent,
          key,
          f,
          priority: priority ?? Runtime.baseLayerAnimPriority(key),
        );
      case {'mhChore': {'file': final String f}} when f.isNotEmpty:
        if (slice.chore(f) == null) {
          log.add(time, 'warning', {
            'what': '$agent: $key $f not in the slice',
          });
          return null;
        }
        final h = playChore(
          f,
          priority:
              priority ??
              (key == 'Walk Animation - Eyes'
                  ? Runtime.eyesPriority
                  : Runtime.baseLayerPriority),
          loop: true,
          remap: remap ?? {'default': agent},
        );
        if (engine.playing.last.agents.isEmpty) {
          log.add(time, 'warning', {'what': '$agent: $key $f drives no agent'});
        }
        return h;
    }
    return null;
  }

  /// An animation-valued base layer (Idle 0x6dd5e6–0x6dd6a3, Idle Face
  /// 0x6dd9fa–0x6ddabd, Eyes 0x6de3aa–0x6de46e): a fresh controller,
  /// looping (flags 0x40) with the clip's length, at [priority], added to
  /// [agent]'s own AnimationManager (0x61f790 on agent+0x50, then 0x95fae0
  /// with flags −1: linked with the Mover; no remap) and played (0x5fc2d0).
  /// The engine advances it. Null, with a warning, when the slice has no
  /// clip of [anm] for [agent].
  ChoreHandle? startBaseClip(
    String agent,
    String key,
    String anm, {
    required int priority,
  }) {
    final clip = engine.clipFor(agent, anm);
    if (clip == null) {
      log.add(time, 'warning', {'what': '$agent: $key $anm not in the slice'});
      return null;
    }
    final c = Controller(length: clip.length, priority: priority, looping: true)
      ..play();
    engine.playClip(agent, anm, c, mover: true, owned: true);
    final h = ChoreHandle(anm, c, loop: true, scheduler: scheduler);
    _handles.add(h);
    c.onStopped.add(snapFn(handleGone(h), 'rt.handleGone', [this, h]));
    return h;
  }
}
