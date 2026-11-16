part of 'engine.dart';

extension ChoreEngineLocation on ChoreEngine {
  /// The look-at's Solve for [la]: the host node must exist (else named
  /// once); a missing input keeps the last axis times (see
  /// formats/telltale/chore-mixing.md, "Solve"). Returns whether it solved
  /// this frame (Solve's result).
  bool _solveLookAt(
    ChoreAgentInst ai,
    SkeletonData? sk,
    LookAtAxes la,
    LookAtSpec spec,
  ) {
    final host = spec.hostNode;
    if (sk == null || _hostIndex(sk, host) == null) {
      problems.add('look-at host ${ai.sceneAgent} has no $host node');
      return false;
    }
    // A target that named no agent when the chore was instanced never
    // aims (ChoreInst._lookAtTargetMissing).
    if (la.targetMissing) return false;
    // The Target Agent goes through the chore's remap, before the camera
    // test.
    final target = spec.targetAgent.isEmpty
        ? ''
        : ai.inst.resolveAgent(spec.targetAgent);
    if (target != spec.targetAgent) {
      final had = la.remapped;
      if (had != null &&
          identical(la.remapOf, spec) &&
          had.targetAgent == target) {
        spec = had;
      } else {
        la.remapOf = spec;
        spec = la.remapped = spec.withTarget(target);
      }
    }
    final input = lookAtInput;
    final d = input?.call(ai.sceneAgent, spec);
    if (d == null) {
      // A target-less look-at (the module default "") has no effect by
      // design; a named target that doesn't resolve is reported.
      if (input != null && spec.targetAgent.isNotEmpty) {
        problems.add(
          'look-at target ${spec.targetAgent} of ${ai.sceneAgent} not found: '
          'its axes hold',
        );
      }
      return false;
    }
    // Into the look-at's own solution (its last one is the rate limit's
    // start).
    final had = la.last;
    final sol = had ?? LookAtSolution(0, 0, 0, 0, 0, 0);
    solveLookAtInto(
      sol,
      d,
      spec.constraints,
      spec.maxPerSecond,
      had != null,
      _dt,
    );
    la.last = sol;
    (lookAtSolutions[ai.sceneAgent] ??= {})[spec.stage] = sol;
    if (la.x case (_, final c)?) c.setTime(axisTime(sol.x, c.length));
    if (la.y case (_, final c)?) c.setTime(axisTime(sol.y, c.length));
    la.xFraction = (sol.x + 1) / 2;
    la.yFraction = (sol.y + 1) / 2;
    return true;
  }

  /// The resource's targeted-blocking frame T at its chore's time, when it
  /// applies (the targeted-blocking gate): the kind-7 `absoluteNode` has
  /// keys and isn't disabled, and the names track (if any) equals the
  /// agent's parent symbol.
  JointValue? _target(ChoreAgentInst ai, ResourceBinding b) {
    final k7 = b.resource.targetedBlocking;
    if (k7 == null || k7.disabled || k7.values.isEmpty) return null;
    // The gate agent is FindAgent(the receiving chore agent's own name),
    // not the remapped scene agent; none (e.g. `default`) means no gate.
    final names = b.resource.targetingNames;
    final gate = slice.agent(ai.agent.name);
    if (names != null && !names.values.isEmpty && gate != null) {
      final n = '${names.values.step(b.choreTime)}'.toLowerCase();
      final parent = parentSymbol(gate.name);
      _gateRead.putIfAbsent(lowerName(gate.name), () => parent);
      if (n != parent) return null;
    }
    final t = k7.transformAt(b.choreTime);
    return t == null ? null : ChoreEngine._joint(t);
  }

  /// A walk path's value this frame, or null when it writes nothing. It
  /// reads the agent its `mAgentName` names in the scene — the chore
  /// agent's own name, not the remapped one. A path blocking resource
  /// (mFlags 0x800) is evaluated at its controller's time; any other at its
  /// parent controller's, the owning chore's (see
  /// formats/telltale/chore-values.md, "Value kinds").
  JointValue? _path(
    ChoreAgentInst ai,
    ResourceBinding b,
    PathBlockingControl p,
  ) {
    final own = ai.agent.name;
    final name = p.agent == own || p.agent == symbolOf(own) ? own : p.agent;
    final agent = slice.agent(name)?.name;
    if (agent == null) {
      problems.add('walk path of ${p.agent}: no such agent, no output');
      return null;
    }
    final world = pathWorld;
    final scene = slice.agent(agent)!.json;
    final List<double>? sceneQ = (scene['rotation'] as List?)
        ?.cast<num>()
        .map((x) => x.toDouble())
        .toList();
    const id = (rotation: [0.0, 0.0, 0.0, 1.0], translation: [0.0, 0.0, 0.0]);
    final (PathTransform, PathTransform)? node;
    if (world != null) {
      node = world.node(agent);
    } else {
      node = (id, id);
      if (parentSymbol(agent) != LocationInfo.rootNode) {
        problems.add(
          'walk path on attached $agent: no parent correction without '
          'pathWorld',
        );
      }
      if (p.keys.any((k) => k.focusAgent != null)) {
        problems.add('walk path focus agents of $agent need pathWorld');
      }
    }
    final v = p.evaluate(
      b.resource.flags & 0x800 != 0 ? b.time : b.choreTime,
      node: node,
      previous:
          world?.moverRotation(agent) ??
          _moverRotation[lowerName(agent)] ??
          sceneQ,
      dt: _pathDt,
      focus: world?.focus,
    );
    if (v == null) return null;
    final (:rotation, :translation) = v;
    return JointValue(
      Quaternion(rotation[0], rotation[1], rotation[2], rotation[3]),
      Vector3(translation[0], translation[1], translation[2]),
    );
  }

  /// The agent's attachment as the gate sees it: the live one, else this
  /// engine's chore attachments, else the scene data.
  LocationInfo? _gateLocation(String agent) =>
      _gateOverride[lowerName(agent)] ??
      locationOf?.call(agent) ??
      _locations[lowerName(agent)] ??
      LocationInfo.parse(slice.agentValue(agent, 'Scene: Location Info')) ??
      _manifestLocation(agent);

  /// The agent node's local transform for the gate: the live one when the
  /// host supplies it, else the scene's.
  JointValue _gateLocal(String agent) {
    if (nodeLocalOf?.call(agent) case final v?) return v;
    final j = slice.agent(agent)?.json ?? const {};
    final t = (j['translation'] as List?)?.cast<num>() ?? const [0, 0, 0];
    final q = (j['rotation'] as List?)?.cast<num>() ?? const [0, 0, 0, 1];
    return JointValue(
      Quaternion(
        q[0].toDouble(),
        q[1].toDouble(),
        q[2].toDouble(),
        q[3].toDouble(),
      ),
      Vector3(t[0].toDouble(), t[1].toDouble(), t[2].toDouble()),
    );
  }

  /// The agent's parent symbol for the targeted-blocking gate:
  /// 0 when it has no parent or every ancestor's node is at the identity,
  /// else crc64(parent node name + parent agent name) — the node name is
  /// the agent's for its root (also when the node names no bone of its
  /// skeleton), the bone's for a bone ([INF] for bones). The identity test
  /// reads each node's live local transform, so a parent a chore moved off
  /// the origin counts though the scene file puts it at the identity (see
  /// formats/telltale/chore-values.md, "Clip movers and targeted blocking").
  String parentSymbol(String agent) {
    final li = _gateLocation(agent);
    if (li == null || !li.attached) return LocationInfo.rootNode;
    // Identity ancestors (e.g. a group at the origin) count as no parent.
    var identity = true;
    for (var a = li.agent, depth = 0; depth < 16; depth++) {
      if (slice.agent(a) == null) break;
      final local = _gateLocal(a);
      final q = local.rotation, t = local.translation;
      if (t.length2 >= 1e-8 || q.x != 0 || q.y != 0 || q.z != 0 || q.w != 1) {
        identity = false;
        break;
      }
      final up = _gateLocation(a);
      if (up == null || !up.attached) break;
      // A bone parent's node holds the bone's pose ([INF] non-identity).
      if (up.node != LocationInfo.rootNode &&
          up.node != symbolOf(up.agent) &&
          _boneName(up.agent, up.node) != null) {
        identity = false;
        break;
      }
      a = up.agent;
    }
    // The parent node is the bone whose Symbol is the node, else the agent's
    // root (a node the skeleton lacks keeps the root): the mine carts'
    // riders name a seat their carts' skeleton lacks, so their names track
    // is crc64(cart + cart) [LOCAL adv_theNetherTrainTile]; a rider on a
    // real bone names crc64(bone + agent). Slice skeletons keep joints the
    // slicer can't name as their 16-hex Symbol, so the CRC continues from
    // that Symbol (see formats/telltale/scene.md, "One attach channel").
    final bone =
        li.node == LocationInfo.rootNode || li.node == symbolOf(li.agent)
        ? null
        : _boneName(li.agent, li.node);
    if (bone != null) identity = false;
    if (identity) return LocationInfo.rootNode;
    return symbolOfConcat(bone ?? li.agent, li.agent);
  }

  LocationInfo? _manifestLocation(String agent) {
    final a = slice.agent(agent);
    final to = a?.json['attachAgent'] as String?;
    if (to == null || to.isEmpty) return null;
    return LocationInfo(
      to,
      (a!.json['attachNode'] as String?) ?? LocationInfo.rootNode,
      const [0, 0, 0, 1],
      const [0, 0, 0],
    );
  }

  String? _boneName(String agent, String node) {
    final stem = slice.agent(agent)?.skeleton;
    final sk = stem == null ? null : slice.skeleton(stem);
    for (final j in sk?.joints ?? const <SkeletonJoint>[]) {
      // Joints the slice couldn't name are stored as their 16-hex Symbol
      // (prop skeletons: obj_mineCart's "root" is 632fd7a5765ba466).
      if (j.name == node || symbolOf(j.name) == node) return j.name;
    }
    return null;
  }

  /// A clip LocationInfo value with its agent name resolved through [ai]'s
  /// remap chain and the scene.
  Object? _resolveLocation(ChoreAgentInst ai, Object? v) {
    if (v is! Map) return v;
    final name = v['mAttachmentAgent'];
    if (name is! String || name.isEmpty) return v;
    final resolved = ai.inst.resolveAgent(name);
    return {...v, 'mAttachmentAgent': slice.agent(resolved)?.name ?? resolved};
  }
}
