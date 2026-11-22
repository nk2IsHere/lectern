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
    // Agents the Lua picks (see formats/telltale/engine-api/saves.md
    // "Animations on agents the Lua picks"): a chore or animation the Lua
    // plays on an agent it names at run time has a `default` agent no scene
    // holds. Each such animation binds to the skeleton it was made for: of
    // the Lua's props' and the slice's skeletons it moves a joint of, the one
    // whose name shares the longest start with the animation's (Telltale
    // names an animation after its rig), then the one whose joints it covers
    // best (a shared root joint alone would pick any one-joint prop). The
    // gap stays listed for `default`; the clip is there for the skeleton.
    if (animCover != null) {
      final skeletons = <String>{
        for (final r in extraRoots)
          if (_ext(r) == 'prop')
            if (loadProp(crc64OfName(r)) case final MetaPropertySet ps)
              ?fileOf(chain.lookup(ps, 'Skeleton File')?.value),
        for (final a in agents) ?a.skeleton,
        for (final b in bindings) ?b.skeleton,
      };
      // An animation a chore already binds to a skeleton is played there
      // (no search); the player's skeletons still get it below, as the Lua
      // plays its `default` chores on the player too (Crafting.lua's
      // placements, which Ep202's Jack and Vos also play in scene chores).
      final boundTo = <String, List<String>>{};
      for (final b in bindings) {
        if (b.skeleton case final skl?) {
          (boundTo[b.animation.toLowerCase()] ??= []).add(skl);
        }
      }
      final wanted = <String>{
        for (final x in gaps)
          if (x.reason.contains('runtime-only') &&
              x.agent.toLowerCase() == 'default')
            x.animation,
        for (final r in extraRoots)
          if (_ext(r) == 'anm') r,
      };
      final have = {
        for (final b in bindings)
          if (b.skeleton != null)
            '${b.animation.toLowerCase()}|${b.skeleton!.toLowerCase()}',
      };
      int prefix(String x, String y) {
        var n = 0;
        while (n < x.length && n < y.length && x[n] == y[n]) {
          n++;
        }
        return n;
      }

      // The rig's name also counts after a lower-case kind word following
      // the rig prefix: skM1_action_zombieAttacksReuben is the zombie's
      // (skM1_zombie201), not skM1_admin's by "skM1_a".
      final kindWord = RegExp(r'^([A-Za-z0-9]+_)[a-z]+_(.+)$');
      int shared(String a, String b) {
        final x = _stem(a), y = _stem(b).toLowerCase();
        final whole = prefix(x.toLowerCase(), y);
        final m = kindWord.firstMatch(x);
        if (m == null) return whole;
        final rest = prefix('${m[1]}${m[2]}'.toLowerCase(), y);
        return rest > whole ? rest : whole;
      }

      final sorted = skeletons.toList()..sort();
      final players = _playerSkeletons().toList()..sort();
      double share((int, int) c) => c.$2 == 0 ? 0 : c.$1 / c.$2;
      for (final anm in wanted.toList()..sort()) {
        var best = (0, 0.0);
        var at = <String>[];
        // The most joints the clip moves in a skeleton it binds to.
        var moved = 0;
        final bound = boundTo[anm.toLowerCase()];
        if (bound != null) {
          // The players measure against the chores' skeletons.
          for (final skl in bound) {
            final c = animCover(anm, skl);
            if (share(c) > best.$2) best = (0, share(c));
            if (c.$1 > moved) moved = c.$1;
          }
        }
        for (final skl in bound == null ? sorted : const <String>[]) {
          final c = animCover(anm, skl);
          if (c.$1 <= 0) continue;
          final score = (shared(anm, skl), share(c));
          final cmp = score.$1 != best.$1
              ? score.$1.compareTo(best.$1)
              : score.$2.compareTo(best.$2);
          if (cmp < 0) continue;
          if (cmp > 0) {
            at = [];
            moved = 0;
          }
          best = score;
          at.add(skl);
          if (c.$1 > moved) moved = c.$1;
        }
        // The player's skeletons too, when the clip moves as many of their
        // joints as of its best match's, and more than a root joint (which
        // a UI arrow's one-joint rig shares with every character): Lua
        // plays many `default` chores on the player (Crafting.lua's
        // placements, `ChorePlayAndWait(chore, 100, "default", player)`),
        // whatever rig the clip is named after. Joint counts, not shares: a
        // smaller rig moved by the same bones has the larger share
        // (skM1_ironGolemPrison against Jesse's for Ep203's placement clips).
        for (final skl in players) {
          if (moved > 1 && !at.contains(skl)) {
            if (animCover(anm, skl).$1 >= moved) at.add(skl);
          }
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

  /// The skeletons of the agents the scenes name as their player
  /// ("Scene - Player" on the scene agent, which Game.lua's Game_GetPlayer
  /// reads). [LOCAL Game.lua]
  Iterable<String> _playerSkeletons() sync* {
    final key = crc64OfName('Scene - Player');
    final seen = <String>{};
    for (final a in agents) {
      if (a.kind != AgentKind.scene) continue;
      final name = chain.lookupCrc(a.localProps, key)?.value;
      if (name is! String || name.isEmpty) continue;
      for (final b in agents) {
        if (b.name.toLowerCase() != name.toLowerCase()) continue;
        if (tagged && b.scene?.toLowerCase() != a.scene?.toLowerCase()) {
          continue;
        }
        if (b.skeleton case final skl? when seen.add(skl.toLowerCase())) {
          yield skl;
        }
      }
    }
  }
}
