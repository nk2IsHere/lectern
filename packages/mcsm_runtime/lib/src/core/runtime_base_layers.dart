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
        scene: a.scene,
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
    String? scene,
  }) {
    switch (value) {
      case {'mhAnim': {'file': final String f}} when f.isNotEmpty:
        return startBaseClip(
          agent,
          key,
          f,
          priority: priority ?? Runtime.baseLayerAnimPriority(key),
          scene: scene,
          // Minecraft2.exe's animation idles move nothing.
          mover: !engine.rules.idlesMoveNothing,
        );
      case {'mhChore': {'file': final String f}} when f.isNotEmpty:
        final chore = slice.chore(f);
        if (chore == null) {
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
          scene: scene,
        );
        if (engine.playing.last.agents.isEmpty) {
          final own = slice.fixes ? _ownRemap(chore, agent, remap) : null;
          if (own != null) {
            h.kill();
            return startBaseLayer(
              agent,
              key,
              value,
              priority: priority,
              remap: own,
              scene: scene,
            );
          }
          log.add(time, 'warning', {'what': '$agent: $key $f drives no agent'});
        }
        return h;
    }
    return null;
  }

  // alloc-cold: a layer that drives no agent, as an agent appears.
  /// The [remap] with the agent of [chore] that stands for a whole crowd as
  /// [agent], or null when [chore] has none or it is that already
  /// (docs/quirks/Q-ep205-crowd-colossus-eyes-drive-nothing.md). The other
  /// agents of such a chore are the targets that the eyes look at. Their places
  /// would take the agent along.
  static Map<String, String>? _ownRemap(
    ChoreData chore,
    String agent,
    Map<String, String>? remap,
  ) {
    for (final a in chore.agents) {
      if (_crowds.contains(a.name) && remap?[a.name] != agent) {
        return {...?remap, a.name: agent};
      }
    }
    return null;
  }

  /// The names in the chores of eyes and faces that no scene has.
  static const _crowds = {'BeaconPerson', 'RivalPerson', 'Colossus'};

  /// An animation-valued base layer: a fresh controller, looping (flags
  /// 0x40) with the clip's length, at [priority], added to [agent]'s own
  /// AnimationManager with flags −1 (linked with the Mover; no remap) and
  /// played (see formats/telltale/chore.md, "Animations owned by props").
  /// The engine advances it. Null, with a warning, when the slice has no
  /// clip of [anm] for [agent]. [mover] false keeps its movers from the
  /// Mover (a Minecraft2.exe style idle's).
  ChoreHandle? startBaseClip(
    String agent,
    String key,
    String anm, {
    required int priority,
    String? scene,
    bool mover = true,
  }) {
    final clip = engine.clipFor(agent, anm);
    if (clip == null) {
      log.add(time, 'warning', {'what': '$agent: $key $anm not in the slice'});
      return null;
    }
    final c = Controller(length: clip.length, priority: priority, looping: true)
      ..play();
    engine.playClip(agent, anm, c, mover: mover, owned: true, scene: scene);
    final h = ChoreHandle(anm, c, loop: true, scheduler: scheduler);
    _handles.add(h);
    c.onStopped.add(snapFn(handleGone(h), 'rt.handleGone', [this, h]));
    return h;
  }
}
