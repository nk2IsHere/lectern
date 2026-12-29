// The frame's evaluation: the values pass, the poses pass, clip layers and
// the targeted-blocking regate.
part of 'engine.dart';

extension ChoreEngineEvaluate on ChoreEngine {
  T _inArena<T>(T Function() f) {
    final outer = jointArena, outerPool = jointMixPool;
    final outerExact = jointSlerpExact;
    jointArena = _arena;
    jointMixPool = _mixPool;
    jointSlerpExact = true;
    try {
      return f();
    } finally {
      jointArena = outer;
      jointMixPool = outerPool;
      jointSlerpExact = outerExact;
    }
  }

  /// A layer for an agent of skeleton [sk]: the frame's next pooled one
  /// (_layers), emptied, as a new layer of [_poseOps] in the poses pass.
  _Layer _layer(SkeletonData? sk) {
    final ops = _poseOps;
    final j = ops == null ? -1 : ops.newLayer();
    final vops = _valueOps;
    final v = vops == null ? -1 : vops.newLayer();
    final pool = _layers;
    if (_layersUsed < pool.length) {
      return pool[_layersUsed++].._reuse(ops, j, vops, v);
    }
    final l = _Layer(ops, j, vops, v);
    pool.add(l);
    _layersUsed++;
    return l;
  }

  /// Copies the records of the agents that finished since the last run into
  /// the pose store and mixes them.
  void _runFinishes() {
    final p = _pending;
    if (p.isEmpty) return;
    final store = poses, run = store.newRun();
    final rt = store.runTimes, t0 = rt?.now() ?? 0;
    for (var i = 0; i < p.length; i++) {
      store.commit(p[i].entity.id, run);
      p[i].pending = false;
    }
    rt?.add(PoseRunKind.copy, false, t0);
    store.run(run);
    p.clear();
  }

  Map<String, AgentState> _evaluate() {
    textureValues.clear();
    _stepClocks();
    _emitEvents();
    _gateRead.clear();
    _gateMoverRotation.clear();
    final perAgent = _perAgent..clear();
    for (final r in _roots) {
      for (final ai in r.agents) {
        if (!_liveAi(ai, r.scene)) continue;
        final sk = _skeletonAi(ai);
        _valueOps = _valueOpsFor(ai.sceneAgent);
        final parts = _gather(ai, sk).parts();
        // Each per-name mover mixer (absoluteNode, pathDistanceNode) enters
        // the agent's Mover mixer +0x70 under the chore controller, so the
        // two meet at the chore's priority.
        (perAgent[ai.sceneAgent] ??= _layer(sk)).addParts(
          parts,
          priority: r.controller.priority,
          mask: _rootMask(r, ai.sceneAgent, sk),
          mergePath: true,
        );
      }
    }
    // Clips played on agents by their own controllers (the WalkAnimator's
    // forward clip and animation-valued base layers): pose and properties;
    // movers only when linked with the Mover (AddAnimation: the base
    // layers' flags −1 keep bit 0x2, the forward clip's −3 clear it).
    // A copy (a clip layer may end while the walk runs), kept from frame to
    // frame.
    final clips = _clipsScratch
      ..clear()
      ..addAll(clipLayers);
    for (var i = 0; i < clips.length; i++) {
      final l = clips[i];
      if (!live(l.agent, l.scene)) continue;
      _valueOps = _valueOpsFor(l.agent);
      if (_clipLayerParts(l) case final p?) {
        final pri = l.controller.priority;
        (perAgent[l.agent] ??= _layer(
          _skeleton(l.agent),
        )).addParts(p, priority: pri);
      }
    }
    _valueOps = null;
    _runValues();
    _driven.addAll(perAgent.keys);
    _valuesUndriven.clear();
    // Finished in [_driven]'s order into the kept map: changed in place
    // while its keys come in the same order, else made again in this order
    // (perf: a map of every driven agent each frame).
    final names = _valueNames, done = _valueStates, slots = _valueSlots;
    var n = 0;
    for (final a in _driven) {
      final slot = _slotOf(a);
      final s = _finish(slot, perAgent[a]);
      if (n < names.length) {
        names[n] = a;
        done[n] = s;
        slots[n] = slot;
      } else {
        names.add(a);
        done.add(s);
        slots.add(slot);
      }
      n++;
    }
    final states = _valuesMap;
    var same = n == states.length && n == _valueKeys.length;
    for (var i = 0; same && i < n; i++) {
      if (!identical(_valueKeys[i], names[i]) && _valueKeys[i] != names[i]) {
        same = false;
      }
    }
    if (same) {
      for (var i = 0; i < n; i++) {
        states[names[i]] = done[i]!;
      }
    } else {
      states.clear();
      _valueKeys.length = 0;
      for (var i = 0; i < n; i++) {
        states[names[i]] = done[i]!;
        _valueKeys.add(names[i]);
      }
      _valuesGen++;
    }
    for (var i = 0; i < n; i++) {
      done[i] = null;
    }
    if (_gateRead.isNotEmpty) _regate(states);
    return states;
  }

  /// [evaluatePoses]: the agents' pose mixers, in [_evaluate]'s order.
  Map<String, AgentState> _evaluatePoses(Map<String, AgentState> values) {
    poses.beginFrame();
    if (_forgotten.isNotEmpty) _despawnForgotten();
    _routePoses();
    final perAgent = _perAgent..clear();
    _held.clear();
    // Agents others hang from mix first, a depth at a time
    // ([attachedParent]); with none, one gather.
    final levels = _attachDepths(values);
    try {
      for (var level = 0; level <= levels; level++) {
        final rt = poses.runTimes, t0 = rt?.now() ?? 0;
        _gatherPoses(levels == 0 ? -1 : level);
        rt?.add(PoseRunKind.walk, false, t0);
        if (level < levels) _mixParents(level, values);
      }
    } finally {
      _poseOps = null;
    }
    // The engine's own values map, unchanged in its keys since the poses
    // last took it: the kept poses map changed in place (perf: a map and
    // an entry per agent each frame); any other map, a new one.
    final Map<String, AgentState> out;
    if (identical(values, _valuesMap) && _posesGen == _valuesGen) {
      out = _posesMap;
      final keys = _valueKeys, sks = _keySkeletons(), slots = _valueSlots;
      for (var i = 0; i < keys.length; i++) {
        final a = keys[i], v = values[a]!, sk = sks[i];
        if (sk == null) {
          out[a] = _poseless(v);
          continue;
        }
        var slot = slots[i];
        if (slot.name != a) slot = _slotOf(a);
        out[a] =
            _posedEarly.remove(a) ??
            _finishPose(slot, perAgent[a], v, hold: _holds(a, sk), sk: sk);
      }
    } else {
      out = {
        for (final MapEntry(key: a, value: v) in values.entries)
          a: _skeleton(a) == null
              ? _poseless(v)
              : _posedEarly.remove(a) ??
                    _finishPose(_slotOf(a), perAgent[a], v, hold: _holds(a)),
      };
      if (identical(values, _valuesMap)) {
        _posesMap = out;
        _posesGen = _valuesGen;
      }
    }
    _runFinishes();
    // Frame scratch: empty between frames (snapshots hold no copy).
    _valuesUndriven.clear();
    return out;
  }

  /// The poses pass's gather of the chores' and clip layers' parts into
  /// each posed agent's layer; [level] >= 0 gathers only the agents of that
  /// attachment depth ([_attachDepths]).
  void _gatherPoses(int level) {
    final perAgent = _perAgent;
    for (final r in _roots) {
      for (final ai in r.agents) {
        if (level >= 0 && (_depth[ai.sceneAgent] ?? 0) != level) continue;
        if (!_liveAi(ai, r.scene)) continue;

        final sk = _skeletonAi(ai);
        // A skeleton-less agent has no pose (its prop clips and blocking are
        // values): nothing to gather (perf).
        if (sk == null) continue;
        _poseOps = _opsFor(ai.sceneAgent);
        // An agent whose routing holds keeps its records of the last frame,
        // and walks again only for its look-ats' private nodes.
        if (_poseOps!.reused) {
          if (_poseOps!.privateLooks) _gatherPrivate(ai, sk, r);
          continue;
        }
        final parts = _gather(ai, sk).parts();
        (perAgent[ai.sceneAgent] ??= _layer(sk)).addParts(
          parts,
          priority: r.controller.priority,
          mask: _rootMask(r, ai.sceneAgent, sk),
          mergePath: true,
        );
      }
    }
    // A copy (a clip layer may end while the walk runs), kept from frame to
    // frame.
    final clips = _clipsScratch
      ..clear()
      ..addAll(clipLayers);
    for (var i = 0; i < clips.length; i++) {
      final l = clips[i];
      if (level >= 0 && (_depth[l.agent] ?? 0) != level) continue;
      if (!live(l.agent, l.scene)) continue;
      final sk = _skeleton(l.agent);
      if (sk == null) continue;
      _poseOps = _opsFor(l.agent);
      if (_poseOps!.reused) continue;
      if (_clipLayerParts(l) case final p?) {
        final pri = l.controller.priority;
        (perAgent[l.agent] ??= _layer(sk)).addParts(p, priority: pri);
      }
    }
    _poseOps = null;
  }

  /// [ai]'s parts of the private look nodes into its agent's layer, by a walk
  /// that writes no records, of the look-ats and the nested chores alone.
  /// The private nodes mix from no other value.
  void _gatherPrivate(ChoreAgentInst ai, SkeletonData sk, ChoreInst r) {
    final kept = _poseOps;
    _poseOps = null;
    _privateOnly = true;
    try {
      final parts = _gather(ai, sk).parts();
      (_perAgent[ai.sceneAgent] ??= _layer(sk)).addParts(
        parts,
        priority: r.controller.priority,
        mask: _rootMask(r, ai.sceneAgent, sk),
        mergePath: true,
      );
    } finally {
      _privateOnly = false;
      _poseOps = kept;
    }
  }

  /// Each posed agent's count of posed agents up its attachment chain into
  /// [_depth], the posed agents others hang from into [_parents]; returns
  /// the deepest count, 0 when no posed agent hangs from another (or the
  /// pass is not over the engine's own values, or no [attachedParent]).
  int _attachDepths(Map<String, AgentState> values) {
    _depth.clear();
    _parents.clear();
    final parentOf = attachedParent;
    if (parentOf == null ||
        onParentPosed == null ||
        !identical(values, _valuesMap)) {
      return 0;
    }
    // By index over the kept keys (perf: no iterator a frame).
    final keys = _valueKeys, byLower = _posedByLower..clear();
    final sks = _keySkeletons();
    for (var i = 0; i < keys.length; i++) {
      if (sks[i] != null) byLower[lowerName(keys[i])] = keys[i];
    }
    var deepest = 0;
    for (var i = 0; i < keys.length; i++) {
      final a = keys[i];
      if (sks[i] == null) continue;
      var depth = 0;
      String? up = parentOf(a);
      // A chain is a few links; the bound stops a loop in bad data.
      for (var n = 0; up != null && n < 16; n++) {
        if (byLower[lowerName(up)] case final p?) {
          depth++;
          _parents.add(p);
        }
        up = parentOf(up);
      }
      if (depth > 0) _depth[a] = depth;
      if (depth > deepest) deepest = depth;
    }
    return deepest;
  }

  /// The posed agents of attachment depth [level] that others hang from,
  /// mixed ahead of the next depth's gather and handed to [onParentPosed];
  /// the pass takes their states from [_posedEarly].
  void _mixParents(int level, Map<String, AgentState> values) {
    final keys = _valueKeys, early = _earlyNames..clear();
    for (var i = 0; i < keys.length; i++) {
      final a = keys[i];
      if ((_depth[a] ?? 0) != level || !_parents.contains(a)) continue;
      final s = _finishPose(
        _slotOf(a),
        _perAgent[a],
        values[a]!,
        hold: _holds(a),
      );
      _posedEarly[a] = s;
      early.add(a);
    }
    // Their poses mix before the next depth gathers, which measures from
    // them.
    _runFinishes();
    for (var i = 0; i < early.length; i++) {
      onParentPosed!(early[i], _posedEarly[early[i]]!);
    }
    early.clear();
  }

  /// Whether [agent]'s skeleton holds its nodes this frame ([mixesFirst]),
  /// noted for the render step's [mixHeld]. Only the unique-name path holds.
  bool _holds(String agent, [SkeletonData? sk]) {
    final first = mixesFirst;
    if (first == null || first(agent)) return false;
    if ((sk ?? _skeleton(agent))?.uniqueNames != true) return false;
    _held.add(agent);
    return true;
  }

  /// [v] with no pose: in place when this evaluation made it (most agents
  /// have no skeleton; perf: a state copied per agent a frame).
  AgentState _poseless(AgentState v) {
    if (v._made != _evals) return ChoreEngine._withPose(v, const {}, const {});
    return v
      .._pose = const {}
      .._absolute = const {};
  }

  /// A clip layer's parts and priority this frame, or null when it adds
  /// nothing.
  /// A clip layer's parts this frame, at its controller's priority, or null
  /// when it adds nothing.
  _Parts? _clipLayerParts(ClipLayer l) {
    if (l.blend case final b?) return _blendLayerParts(l, b);
    if (l is JointTurn) return _turnParts(l);
    if (l is JointPose) return _poseParts(l);
    final c = l.controller;
    final w = c.contribution;
    // The kept records hold while the layer adds something or nothing as
    // now, and take its time and weight of each frame.
    if (!_patchOn(_poseOps, c, _patchLayer)) return null;
    final clip = _clipFor(l.agent, l.anm);
    if (clip == null) return null;
    final sk = _skeleton(l.agent);
    final layer = _layer(sk);
    final ops = layer.ops;
    if (_wantJoints && sk != null && ops != null) {
      final gm = l is BodyClip ? _groupMask(l.groups, sk) : ChoreEngine._noMask;
      if (gm.drop) return layer.parts();
      final a = ops.assets, plan = a.plan(clip, sk, gm, null);
      ops.writeSample(
        layer.joints,
        plan,
        a.planJoints(plan),
        c.time,
        w,
        c.priority,
        1,
        false,
        -1,
      );
      _patchSample(ops, c, _patchWeight);
    }
    final pcs = _wantValues ? clip.propertyList : const <Control>[];
    for (var pci = 0; pci < pcs.length; pci++) {
      final pc = pcs[pci];
      if (pc.disabled || pc.kind != _kindProperty) continue;
      layer.prop(_name(pc), pc, c.time, c.priority, w, 1, this, null);
    }
    if (_wantValues && l.mover) {
      final pushes = !ChoreEngine._pausedChain(c);
      for (final mc in clip.movers) {
        if (mc.disabled || mc.kind != _kindMover) continue;
        if (ChoreEngine._isRelativeNode(mc) && !pushes) continue;
        if (mc.transformAt(c.time) case final v?) {
          layer.joint(
            ChoreEngine._isRelativeNode(mc)
                ? moverRelative
                : ChoreEngine._isTransient(mc)
                ? moverTransient
                : moverAbsolute,
            ChoreEngine._joint(v),
            c.priority,
            w,
            1,
            mc.additive,
          );
        }
      }
    }
    return layer.parts();
  }

  /// The targeted-blocking gate runs when the Mover pulls its BlockingValue,
  /// after the frame's property flush has re-parented the node; this engine
  /// gates while it gathers, before the frame's values are written. So when
  /// a chore changes a gated agent's `Scene: Location Info` in the same
  /// frame (netherAxel_1: Axel leaves the cart as his walk clip, gated to
  /// "no parent", starts), the agent's movers are mixed again with the gate
  /// reading the new attachment; else the clip would play unwrapped for a
  /// frame, at its parent's origin.
  void _regate(Map<String, AgentState> states) {
    // The gated agents first, in the states' order (perf: a copy of every
    // state entry each frame; the loop below writes states).
    final gated = <String>[];
    final gateRead = _gateRead;
    states.forEach((agent, _) {
      if (gateRead.containsKey(lowerName(agent))) gated.add(agent);
    });
    for (final agent in gated) {
      final st = states[agent]!;
      final key = lowerName(agent);
      final seen = _gateRead[key]!;
      final li = LocationInfo.parse(
        st.transientProperties[ChoreEngine._locationInfo] ??
            st.properties[ChoreEngine._locationInfo],
      );
      if (li == null) continue;
      _gateOverride[key] = li;
      try {
        if (parentSymbol(agent) == seen) continue;
        if (_gateMoverRotation[key] case (final prev,)) {
          if (prev == null) {
            _moverRotation.remove(key);
          } else {
            _moverRotation[key] = prev;
          }
        }
        final sk = _skeleton(agent);
        // The agent's records again, mixed alone.
        final slot = _slotOf(agent);
        // alloc: a regated agent's first values
        _valueOps = _valueOpsAgain(slot, slot.values ??= ValueOps());
        final layer = _layer(sk);
        for (final r in _roots) {
          for (final ai in r.agents) {
            if (ai.sceneAgent != agent || !live(agent, r.scene)) continue;
            layer.addParts(
              _gather(ai, sk).parts(),
              priority: r.controller.priority,
              mask: _rootMask(r, ai.sceneAgent, sk),
              mergePath: true,
            );
          }
        }
        for (final l in clipLayers) {
          if (l.agent != agent || !live(agent, l.scene)) continue;
          if (_clipLayerParts(l) case final p?) {
            final pri = l.controller.priority;
            layer.addParts(p, priority: pri);
          }
        }
        _valueOps = null;
        _runValues(layer);
        states[agent] = _withMovers(st, slot);
      } finally {
        _valueOps = null;
        _gateOverride.remove(key);
      }
    }
  }

  int? _hostIndex(SkeletonData sk, String host) {
    final byHost = _hosts[sk] ??= {};
    if (byHost.containsKey(host)) return byHost[host];
    for (final (i, j) in sk.joints.indexed) {
      if (j.name == host ||
          j.name == symbolOf(host) ||
          symbolOf(j.name) == host) {
        return byHost[host] = i;
      }
    }
    return byHost[host] = null;
  }

  /// [_skeleton] of each of [_valueKeys] by index, made again when the
  /// keys change or the slice's names may resolve differently.
  List<SkeletonData?> _keySkeletons() {
    final s = slice, keys = _valueKeys, out = _keySkeletonList;
    final epoch = s.namesCacheable ? s.agentEpoch : -1;
    if (epoch < 0 ||
        epoch != _keySkeletonEpoch ||
        s.snapReads != _keySkeletonReads ||
        _valuesGen != _keySkeletonGen ||
        out.length != keys.length) {
      out.length = 0;
      for (var i = 0; i < keys.length; i++) {
        out.add(_skeleton(keys[i]));
      }
      _keySkeletonEpoch = epoch;
      _keySkeletonReads = s.snapReads;
      _keySkeletonGen = _valuesGen;
    }
    return out;
  }

  /// [ai]'s lookups, made again when the slice's names may resolve
  /// differently ([SliceIndex.agentEpoch]).
  _Lookups _lookups(ChoreAgentInst ai) {
    final s = slice;
    // alloc: once per chore agent instance
    final l = (ai.lookups ??= _Lookups()) as _Lookups;
    final epoch = s.namesCacheable ? s.agentEpoch : -1;
    if (epoch < 0 || l.epoch != epoch || l.reads != s.snapReads) {
      l
        ..epoch = epoch
        ..reads = s.snapReads
        ..stemMade = false
        ..skeletonMade = false
        ..liveMade = false;
    }
    return l;
  }

  /// [live] of [ai]'s scene agent in [scene], kept in its lookups.
  bool _liveAi(ChoreAgentInst ai, String? scene) {
    final l = _lookups(ai);
    if (!l.liveMade || !identical(l.liveScene, scene)) {
      l
        ..live = live(ai.sceneAgent, scene)
        ..liveScene = scene
        ..liveMade = true;
    }
    return l.live;
  }

  /// The skeleton stem of [ai]'s scene agent, kept in its lookups.
  String? _stemAi(ChoreAgentInst ai) {
    final l = _lookups(ai);
    if (!l.stemMade) {
      l
        ..stem = slice.agent(ai.sceneAgent)?.skeleton
        ..stemMade = true;
    }
    return l.stem;
  }

  /// [_skeleton] of [ai]'s scene agent, kept in its lookups.
  SkeletonData? _skeletonAi(ChoreAgentInst ai) {
    final l = _lookups(ai);
    if (!l.skeletonMade) {
      final stem = _stemAi(ai);
      l
        ..skeleton = stem == null ? null : slice.skeleton(stem)
        ..skeletonMade = true;
    }
    return l.skeleton;
  }

  SkeletonData? _skeleton(String agent) {
    final stem = slice.agent(agent)?.skeleton;
    return stem == null ? null : slice.skeleton(stem);
  }

  String _name(Control c) {
    if (c.name != c.crc) _names[c.crc] = c.name;
    return c.crc;
  }
}

/// A chore agent instance's lookups of its scene agent (ChoreAgentInst
/// .lookups), each made on its first ask in an epoch.
final class _Lookups {
  int epoch = -1, reads = 0;
  bool liveMade = false, stemMade = false, skeletonMade = false;
  bool live = false;
  String? liveScene, stem;
  SkeletonData? skeleton;

  /// The engine's _transientKeys, made once whatever the epoch.
  Set<String>? transientKeys;
}
