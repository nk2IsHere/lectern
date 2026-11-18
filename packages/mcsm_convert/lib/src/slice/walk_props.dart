part of 'slice_walk.dart';

extension _WalkProps on _Walk {
  // Whether [agentName] is an agent where a chore of [scene] plays (as
  // [bind] finds it): only a live agent has a Style component.
  bool live(String agentName, String? scene) {
    final low = agentName.toLowerCase();
    if (!tagged) return byName.containsKey(low);
    if (scene != null) {
      return byScene[scene.toLowerCase()]?.containsKey(low) == true ||
          byScene.entries.any(
            (e) => !threeDKeys.contains(e.key) && e.value.containsKey(low),
          );
    }
    return byScene.values.any((m) => m.containsKey(low));
  }

  void style(String guide, String agentName, String? scene) {
    if (!live(agentName, scene)) return;
    final key =
        '${guide.toLowerCase()}|${agentName.toLowerCase()}|'
        '${scene?.toLowerCase()}';
    if (!styled.add(key)) return;
    final n = input.nameOf(crc64OfName('$guide.style'));
    // S2's guides are `<guide>-IDLES.prop` (its moods' idle chores, which
    // the style system starts on the agent from a chore's transitions or
    // StyleGuideSetMoodGroupIdle without any chore naming them; see
    // formats/s2/chores.md "Style idles").
    final idles = loadProp(crc64OfName('$guide-IDLES.prop'));
    final style = n == null ? null : roots[n.toLowerCase()];
    final refs = {
      if (style != null) ...handleRefs(style).keys,
      if (idles != null) ...handleRefs(idles).keys,
    };
    for (final crc in refs) {
      final f = input.nameOf(crc);
      if (f == null) continue;
      switch (_ext(f)) {
        case 'anm':
          bind(f, agentName, 'style:$guide@$agentName', scene);
        case 'chore':
          final c = roots[f.toLowerCase()];
          if (c is! MetaObject) continue;
          styleBound.add(f.toLowerCase());
          process(
            c,
            f,
            {'default': agentName, 'Default': agentName, 'DEFAULT': agentName},
            const {},
            scene,
          );
      }
    }
  }

  void _choreRoots() {
    // Chore roots: referenced by a file that isn't a chore, prop or scene (the
    // dialog), or named by the game's Lua (an extra root: Notification.lua's
    // ui_notification_backgroundWidth.chore, whose clip animates a UI agent).
    final luaNamed = {for (final r in extraRoots) r.toLowerCase()};
    final chores = (files['chore'] ?? const <String>{}).toList()..sort();
    // Chores only style guides name: played on the styled agents found
    // below, else (no agent sets the guide) walked as roots at the end.
    for (final c in chores) {
      final from = referrers[c.toLowerCase()] ?? const <String>{};
      final rootFrom = from.where(
        (r) => !const {'chore', 'prop', 'scene'}.contains(_ext(r)),
      );
      if (!luaNamed.contains(c.toLowerCase())) {
        if (rootFrom.isEmpty) continue;
        if (rootFrom.every((r) => _ext(r) == 'style')) {
          styleOnly.add(c);
          continue;
        }
      }
      // A prop callback's chore plays on the agents that name it (below).
      if (callbackBound.contains(c.toLowerCase())) continue;
      // A bulk idle plays on the agents of its face (below).
      if (bulkBound.contains(c.toLowerCase())) continue;
      final r = roots[c.toLowerCase()];
      if (r is! MetaObject) continue;
      for (final sc in tagged ? choreScenes(r, from) : const [null]) {
        process(r, c, const {}, const {}, sc);
      }
    }
    for (final (n, r, agent) in callbackPlays) {
      process(r, n, {'default': agent.name}, const {}, agent.scene);
    }
    for (final (n, r, agent) in bulkPlays) {
      final local = agent.localProps;
      process(
        r,
        n,
        {
          if (chain.lookup(local, 'Idle Agent Remap')?.value
              case final MetaMap m)
            for (final (k, v) in m.entries)
              if (k is String && v is String) k: v,
          'default': agent.name,
        },
        const {},
        agent.scene,
      );
    }
  }

  void _agentProps() {
    // Animations and chores an agent's props name play on that agent; such
    // chores address it as "default" [INF], a base layer's with the agent's
    // "Idle Agent Remap" too. Every scene's agents: the UI scenes' play their
    // base layers as well (see formats/telltale/engine-api/walking.md "The
    // walk animator").
    for (final agent in agents) {
      final agentName = agent.name;
      final local = agent.localProps;
      final idleRemap = <String, String>{
        if (chain.lookup(local, 'Idle Agent Remap')?.value case final MetaMap m)
          for (final (k, v) in m.entries)
            if (k is String && v is String) k: v,
        'default': agentName,
      };
      final sets = <(String, MetaPropertySet)>[
        ('scene', local),
        for (final p in chain.parentsInOrder(local))
          if (loadProp(p) case final MetaPropertySet ps)
            (input.nameOf(p) ?? hex64(p), ps),
      ];
      for (final (propName, ps) in sets) {
        for (final guide in styleGuideNames(ps)) {
          style(guide, agentName, agent.scene);
        }
        for (final g in ps.groups) {
          for (final (key, v) in g.entries) {
            for (final crc in handleRefs(v).keys) {
              final n = input.nameOf(crc);
              if (n == null) continue;
              switch (_ext(n)) {
                case 'anm':
                  bind(n, agentName, 'prop:$propName@$agentName', agent.scene);
                case 'bgm':
                  _blendGraphs(n, agentName, propName, agent.scene);
                case 'chore':
                  final c = roots[n.toLowerCase()];
                  if (c is MetaObject) {
                    process(
                      c,
                      n,
                      _baseLayerKeys.contains(key)
                          ? idleRemap
                          : {'default': agentName},
                      const {},
                      agent.scene,
                    );
                  }
              }
            }
          }
        }
      }
    }
  }

  /// An S2 blend graph manager an agent's props name ("Locomotion Blend
  /// Graph Manager"): its idle clip and its start, loop and stop graphs'
  /// entries play on that agent, a chore entry with `default` as the agent
  /// (formats/s2/walk-animator.md "The blend graphs").
  void _blendGraphs(String bgm, String agentName, String prop, String? scene) {
    void follow(String file, String via) {
      final r = roots[file.toLowerCase()] ?? _tryRoot(file);
      if (r == null) return;
      for (final crc in handleRefs(r).keys) {
        final n = input.nameOf(crc);
        if (n == null) continue;
        switch (_ext(n)) {
          case 'anm':
            bind(n, agentName, '$via@$agentName', scene);
          case 'bgh':
            follow(n, 'bgh:$n');
          case 'chore':
            final c = roots[n.toLowerCase()] ?? _tryRoot(n);
            if (c is MetaObject) {
              process(c, n, {'default': agentName}, const {}, scene);
            }
        }
      }
    }

    follow(bgm, 'prop:$prop:$bgm');
  }

  void _styleOnly() {
    for (final c in styleOnly) {
      if (styleBound.contains(c.toLowerCase())) continue;
      final r = roots[c.toLowerCase()];
      if (r is! MetaObject) continue;
      final from = referrers[c.toLowerCase()] ?? const <String>{};
      for (final sc in tagged ? choreScenes(r, from) : const [null]) {
        process(r, c, const {}, const {}, sc);
      }
    }
  }

  void _dialogItems() {
    // AnimOrChore values a dialog's logic items set on an agent (the
    // temple hub interior's rule sets Jesse's "Walk Animation - Forward" to
    // skM1_move_minecraftGMWalkSlow.anm): the WalkAnimator and the base
    // layers play them on that agent, in the dialog's scene.
    for (final d in (files['dlog'] ?? const <String>{}).toList()..sort()) {
      final r = roots[d.toLowerCase()];
      if (r is! MetaObject) continue;
      final scene = dialogScene[d.toLowerCase()];
      for (final (agentName, ps) in _logicItemProps(r)) {
        for (final crc in handleRefs(ps).keys) {
          final n = input.nameOf(crc);
          if (n == null) continue;
          switch (_ext(n)) {
            case 'anm':
              bind(n, agentName, 'dlog:$d@$agentName', scene);
            case 'chore':
              final c = roots[n.toLowerCase()];
              if (c is MetaObject && _hasAgent(c, 'default')) {
                process(c, n, {'default': agentName}, const {}, scene);
              }
          }
        }
      }
    }
  }
}
