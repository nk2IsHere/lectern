part of 'slice_walk.dart';

extension _WalkBinds on _Walk {
  // A skeleton-less agent (a prop) gets a sidecar-only prop clip. In
  // episode mode the via names the agent's scene (`…@<agent>@<scene>`).
  void bindTo(String anm, SliceAgent a, String via) => bindings.add(
    AnimBinding(
      anm,
      a.skeleton,
      a.name,
      tagged && a.scene != null ? '$via@${a.scene}' : via,
    ),
  );

  /// A play on an agent made at run time (a chore's `defaultWeapon` the
  /// Lua remaps to the weapon it holds): a gap, and its clip converted as a
  /// prop clip, which a skeleton-less agent plays (the weapon's own moves
  /// in an attack) and a skinned one never reads. A `default` the Lua picks
  /// binds to skeletons instead (walk_lua.dart).
  void _runtimeOnly(String anm, String agentName, String via) {
    gaps.add(ClipGap(anm, agentName, via, 'not in scene (runtime-only)'));
    if (agentName.toLowerCase() != 'default') {
      bindings.add(AnimBinding(anm, null, agentName, via));
    }
  }

  void bind(String anm, String agentName, String via, String? scene) {
    attempted.add(anm.toLowerCase());
    final low = agentName.toLowerCase();
    if (!tagged) {
      final a = byName[low];
      if (a == null) {
        unresolved.add(
          Unresolved(agentName, 'agent', via, 'not in scene (runtime-only)'),
        );
        _runtimeOnly(anm, agentName, via);
      } else {
        bindTo(anm, a, via);
      }
      return;
    }
    if (scene != null) {
      if (byScene[scene.toLowerCase()]?[low] case final a?) {
        return bindTo(anm, a, via);
      }
      // A node chain's scene is added over its dialog's scene, which
      // stays open (SceneLoader.lua): the recap's Narrator.
      for (final host in liveWith[scene.toLowerCase()] ?? const <String>[]) {
        if (byScene[host.toLowerCase()]?[low] case final a?) {
          return bindTo(anm, a, via);
        }
      }
    }
    // The UI, logic and overlay scenes are live beside every 3D scene.
    final global = [
      for (final MapEntry(:key, :value) in byScene.entries)
        if (!threeDKeys.contains(key)) ?value[low],
    ];
    if (global.isNotEmpty) return bindTo(anm, global.last, via);
    final candidates = [
      for (final sc in threeD) ?byScene[sc.toLowerCase()]?[low],
    ];
    // An agent no scene of the slice holds is made at run time, whatever
    // scene the chore plays in: a combat chore's `default` and
    // `defaultWeapon`, which the combat Lua's ChorePlay remaps to the
    // fighter and the weapon it holds, and `obj_snowball201A`…, which
    // CombatSnowGolemAI.lua remaps to the golem's projectiles. [LOCAL]
    if (candidates.isEmpty) {
      unresolved.add(
        Unresolved(agentName, 'agent', via, 'not in scene (runtime-only)'),
      );
      _runtimeOnly(anm, agentName, via);
      return;
    }
    if (scene != null) {
      unresolved.add(
        Unresolved(agentName, 'agent', via, 'not in scene $scene'),
      );
      gaps.add(ClipGap(anm, agentName, via, 'not in scene $scene'));
      return;
    }
    // The chore's scene is unknown: it may play in any of them.
    for (final a in candidates) {
      bindTo(anm, a, via);
    }
    if (candidates.map((a) => a.skeleton).toSet().length > 1) {
      unresolved.add(
        Unresolved(
          agentName,
          'agent',
          via,
          'scene unknown: $agentName in '
              '${candidates.map((a) => a.scene).join(', ')}',
        ),
      );
    }
  }

  String? fileOf(Object? h) {
    final crc = _crc(h);
    return crc == 0 ? null : input.nameOf(crc);
  }

  // A voice line's lipsync clip and recording: the LanguageRes's own handles first
  // (lines can reuse another line's recording), else the <id>.anm/.wav convention.
  void voice(int crc, String agentName, String from, String? scene) {
    final (id, res) = lines[crc]!;
    final anm =
        fileOf(res['mhAnimation']) ?? input.nameOf(crc64OfName('$id.anm'));
    final wav =
        fileOf(res['mhVoiceData']) ?? input.nameOf(crc64OfName('$id.wav'));
    if (wav != null) add(wav, from);
    if (anm != null) {
      add(anm, from);
      bind(anm, agentName, 'lipsync:$id@$agentName', scene);
    } else if (((res['mFlags'] as int?) ?? 0) & 32 == 0) {
      // Flag 32: the line has no lipsync animation.
      unresolved.add(
        Unresolved(
          '$id',
          'voiceLine',
          'lipsync:$id@$agentName',
          'no lipsync animation',
        ),
      );
    }
  }

  void process(
    MetaObject chore,
    String choreName,
    Map<String, String> remap,
    Map<int, (MetaObject, MetaObject)> scope,
    String? scene, {
    ({String parent, String agent})? nestedFrom,
  }) {
    final sig =
        '${choreName.toLowerCase()}|${(remap.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}|${scene?.toLowerCase()}'
        '|${nestedFrom?.parent.toLowerCase()}=${nestedFrom?.agent.toLowerCase()}';
    if (!visited.add(sig)) return;
    final resources = (chore.extra['resources'] as List? ?? const [])
        .cast<MetaObject>();
    final agents = (chore.extra['agents'] as List? ?? const [])
        .cast<MetaObject>();
    // A nested chore played by a parent chore agent instantiates exactly
    // one of its agents (see formats/telltale/chore.md "Nested and embedded
    // chores"): the parent's name through the resource's `Chore- Agent Name
    // Remap`, else the nested `default`. It drives the parent's agent.
    MetaObject? only;
    if (nestedFrom != null) {
      MetaObject? find(String n) {
        final low = n.toLowerCase();
        for (final a in agents) {
          if ((a['mAgentName'] as String).toLowerCase() == low) return a;
        }
        return null;
      }

      only = find(nestedFrom.parent) ?? find('default');
    }
    // This level's embedded chores by name CRC: siblings play each other by it.
    final local = <int, (MetaObject, MetaObject)>{};
    for (final res in resources) {
      final e = res.extra['embedded'];
      final crc = _crc(res['mhObject']);
      if (res['mbEmbedded'] == true &&
          e is MetaObject &&
          e.type == 'Chore' &&
          crc != 0) {
        local[crc] = (res, e);
      }
    }
    final inScope = {...scope, ...local};
    final walked = <int>{};
    String embeddedName(int crc) => '$choreName#${hex64(crc)}';

    for (final ca in agents) {
      if (nestedFrom != null && !identical(ca, only)) continue;
      final raw = ca['mAgentName'] as String;
      final agentName = nestedFrom?.agent ?? remap[raw] ?? raw;
      // This agent's nested chores: their agent named by this level's
      // name through the resource's remap.
      ({String parent, String agent}) from(MetaObject res) =>
          (parent: _nestedName(res, raw, chain), agent: agentName);
      for (final idx in (ca['mResources'] as List? ?? const []).cast<int>()) {
        if (idx < 0 || idx >= resources.length) continue;
        final res = resources[idx];
        final via = 'chore:$choreName#$idx@$agentName';
        final child = _childRemap(res, remap, chain);
        for (final guide in styleGuideNames(res['mControlAnimation'])) {
          style(guide, agentName, scene);
        }
        // AnimOrChore values the resource keys on this agent (cs_competition_21
        // sets Petra's "Walk Animation - Forward" to her pickaxe walk chore):
        // the WalkAnimator and the base layers play them on it, a chore
        // addressing it as `default` (see formats/telltale/engine-api/
        // walking.md "A chore-valued forward").
        for (final h in _animOrChoreKeys(res['mControlAnimation'])) {
          final n = input.nameOf(h);
          if (n == null) continue;
          switch (_ext(n)) {
            case 'anm':
              bind(n, agentName, 'key:$choreName#$idx@$agentName', scene);
            case 'chore':
              final c = roots[n.toLowerCase()];
              if (c is MetaObject) {
                process(c, n, {'default': agentName}, const {}, scene);
              }
          }
        }
        final crc = _crc(res['mhObject']);
        // A Procedural_LookAt plays its X/Y Axis Chore (resource
        // properties, AnimOrChore) on this agent: an axis chore addresses
        // it as `default` (see formats/telltale/chore-mixing.md, look-ats).
        if (res['mhObject'] case MetaHandleBase(
          :final typeCrc,
        ) when typeCrc == _lookAtType) {
          final props = res['mResourceProperties'];
          if (props is MetaPropertySet) {
            for (final key in const ['X Axis Chore', 'Y Axis Chore']) {
              final v = chain.lookup(props, key)?.value;
              if (v is! MetaObject) continue;
              for (final h in [v['mhAnim'], v['mhChore']]) {
                final n = input.nameOf(_crc(h));
                if (n == null) continue;
                switch (_ext(n)) {
                  case 'anm':
                    bind(
                      n,
                      agentName,
                      'lookat:$choreName#$idx@$agentName',
                      scene,
                    );
                  case 'chore':
                    final c = roots[n.toLowerCase()];
                    if (c is MetaObject) {
                      process(c, n, {'default': agentName}, const {}, scene);
                    }
                }
              }
            }
          }
          continue;
        }
        final own = local[crc];
        if (own != null && identical(own.$1, res)) {
          process(
            own.$2,
            embeddedName(crc),
            child,
            inScope,
            scene,
            nestedFrom: from(res),
          );
          walked.add(crc);
          continue;
        }
        if (crc == 0) continue;
        if (lines.containsKey(crc)) {
          voice(crc, agentName, choreName, scene);
          continue;
        }
        final n = input.nameOf(crc);
        if (n == null) {
          final sibling = inScope[crc];
          if (sibling != null) {
            process(
              sibling.$2,
              embeddedName(crc),
              child,
              inScope,
              scene,
              nestedFrom: from(res),
            );
            walked.add(crc);
          }
          continue; // otherwise listed as an unnamed handle
        }
        switch (_ext(n)) {
          case 'anm':
            bind(n, agentName, via, scene);
          case 'chore':
            final c = roots[n.toLowerCase()];
            if (c is MetaObject) {
              process(c, n, child, const {}, scene, nestedFrom: from(res));
            }
        }
      }
    }
    // Embedded chores no agent holds and no sibling plays still run (most do).
    final played = {
      for (final (_, e) in local.values)
        for (final r
            in (e.extra['resources'] as List? ?? const []).cast<MetaObject>())
          _crc(r['mhObject']),
    };
    for (final MapEntry(key: crc, value: (res, e)) in local.entries) {
      if (walked.contains(crc) || played.contains(crc)) continue;
      process(
        e,
        embeddedName(crc),
        _childRemap(res, remap, chain),
        inScope,
        scene,
      );
    }
  }
}
