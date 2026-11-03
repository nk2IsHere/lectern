part of 'slice_walk.dart';

extension _WalkLua on _Walk {
  void _callbacks() {
    // Prop callbacks ([luaCallbacks]): (chore, agent) pairs, each chore
    // walked with `default` bound to the agent below, not as a root.

    if (luaCallbacks.isNotEmpty) {
      for (final agent in agents) {
        final local = agent.localProps;
        final named = <String>{};
        for (final set in [
          local,
          for (final p in chain.parentsInOrder(local)) ?loadProp(p),
        ]) {
          for (final g in set.groups) {
            for (final (_, v) in g.entries) {
              if (v is String) named.addAll(luaCallbacks[v] ?? const {});
            }
          }
        }
        for (final c in named.toList()..sort()) {
          final n = input.nameOf(crc64OfName(c));
          final r = n == null ? null : roots[n.toLowerCase()];
          if (r is MetaObject && _hasAgent(r, 'default')) {
            callbackPlays.add((n!, r, agent));
          }
        }
      }
    }
    callbackBound = {for (final (c, _, _) in callbackPlays) c.toLowerCase()};
  }

  void _bulkIdles() {
    // Bulk idles (ChoreUtilities.lua AgentSetBulkIdles and its scene-local
    // copies, e.g. SkylandTownDestroyed_SetBulkIdles): the Lua sets each
    // listed agent's "Walk Animation - Idle" to `<base>_<Skeleton Face>
    // .chore`, a base-layer chore whose one agent is `default`. The base
    // and the agent list are built at run time, so: a `default`-only chore
    // of a scene (its mChoreSceneFile, or named after it) ending in
    // `_<face>.chore` plays as a base layer on every agent of that scene
    // whose "Skeleton Face" is <face> (Ep105's crowd in
    // adv_skylandTownDestroyed: genericStandAction_jesse/ivor/petra).
    {
      final byFace = <(String, String), List<SliceAgent>>{};
      for (final agent in agents) {
        // A single-scene slice tags no agent: the walked scene.
        final sc = agent.scene ?? sceneName;
        final face = chain.lookup(agent.localProps, 'Skeleton Face')?.value;
        if (face is! String || face.isEmpty) continue;
        byFace
            .putIfAbsent((sc.toLowerCase(), face.toLowerCase()), () => [])
            .add(agent);
      }
      if (byFace.isNotEmpty) {
        for (final c in (files['chore'] ?? const <String>{}).toList()..sort()) {
          final r = roots[c.toLowerCase()];
          if (r is! MetaObject) continue;
          final names = [
            for (final a
                in (r.extra['agents'] as List? ?? const []).cast<MetaObject>())
              (a['mAgentName'] as String).toLowerCase(),
          ];
          if (names.length != 1 || names.single != 'default') continue;
          final stem = _stem(c).toLowerCase();
          final own = (r['mChoreSceneFile'] as String? ?? '').toLowerCase();
          for (final MapEntry(key: (sc, face), value: list) in byFace.entries) {
            if (!stem.endsWith('_$face')) continue;
            if (own != sc && !stem.startsWith('${_stem(sc)}_')) continue;
            for (final agent in list) {
              bulkPlays.add((c, r, agent));
            }
          }
        }
      }
    }
    bulkBound = {for (final (c, _, _) in bulkPlays) c.toLowerCase()};
  }

  void _luaPicked() {
    final animCover = this.animCover;
    // Agents the Lua picks: a chore the Lua plays onto an agent it names at
    // run time (`ChorePlay(chore, p, "default", agent)`: the arrows
    // QuickTimeEvent_UI creates from ui_action_arrowCurved.prop, the stat
    // bars Menu_Stats fills) has a `default` agent no scene holds, and
    // PlayAnimation plays an animation the Lua names on such an agent
    // (ui_action_arrowCurved.anm). The exe matches an animation's values
    // to the agent's joints by name at play time. Each such animation binds
    // to the skeleton it was made for: of the Lua's props' and the slice's
    // agents' skeletons that it moves a joint of, the one whose name shares
    // the longest start with the animation's (ui_cubeStat_barPercentage →
    // ui_cubeStat_bar; Telltale names an animation after its rig), then the
    // one whose joints it covers best (a shared root joint alone would pick
    // any 1-joint prop: Ep101's obj_beamBeaconTownFair). The gap stays
    // listed for `default`; the clip is there for the skeleton.
    if (animCover != null) {
      final skeletons = <String>{
        for (final r in extraRoots)
          if (_ext(r) == 'prop')
            if (loadProp(crc64OfName(r)) case final MetaPropertySet ps)
              ?fileOf(chain.lookup(ps, 'Skeleton File')?.value),
        for (final a in agents) ?a.skeleton,
        for (final b in bindings) ?b.skeleton,
      };
      // An animation a chore already binds to a skeleton is played there;
      // only one with no skeleton binding at all waits for an agent the Lua
      // picks.
      final boundToSkeleton = {
        for (final b in bindings)
          if (b.skeleton != null) b.animation.toLowerCase(),
      };
      final wanted = <String>{
        for (final x in gaps)
          if (x.reason.contains('runtime-only') &&
              x.agent.toLowerCase() == 'default')
            x.animation,
        for (final r in extraRoots)
          if (_ext(r) == 'anm') r,
      }..removeWhere((a) => boundToSkeleton.contains(a.toLowerCase()));
      final have = {
        for (final b in bindings)
          if (b.skeleton != null)
            '${b.animation.toLowerCase()}|${b.skeleton!.toLowerCase()}',
      };
      int shared(String a, String b) {
        final x = _stem(a).toLowerCase(), y = _stem(b).toLowerCase();
        var n = 0;
        while (n < x.length && n < y.length && x[n] == y[n]) {
          n++;
        }
        return n;
      }

      final sorted = skeletons.toList()..sort();
      for (final anm in wanted.toList()..sort()) {
        var best = (0, 0.0);
        var at = <String>[];
        for (final skl in sorted) {
          final c = animCover(anm, skl);
          if (c <= 0) continue;
          final score = (shared(anm, skl), c);
          final cmp = score.$1 != best.$1
              ? score.$1.compareTo(best.$1)
              : score.$2.compareTo(best.$2);
          if (cmp < 0) continue;
          if (cmp > 0) at = [];
          best = score;
          at.add(skl);
        }
        for (final skl in at) {
          if (have.contains('${anm.toLowerCase()}|${skl.toLowerCase()}')) {
            continue;
          }
          attempted.add(anm.toLowerCase());
          bindings.add(AnimBinding(anm, skl, '', 'lua-agent:$skl'));
        }
      }
    }
  }
}
