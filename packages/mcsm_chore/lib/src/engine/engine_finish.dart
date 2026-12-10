part of 'engine.dart';

extension ChoreEngineFinish on ChoreEngine {
  /// The private look-at nodes of [agent] onto its posed joints: node
  /// `<host>:procedural look` sits between the host and its parent with a
  /// zero translation, so the host's local becomes (P·Q, P·T). The absolute
  /// pose (the look-at's stage-0 source, bones only) doesn't see it.
  ///
  /// The node blends from its rest by the look-ats' contributions and rests
  /// when none drives it (chore-mixing.md "Rotate Host Node").
  ///
  /// Returns the looks after [parts] (null: none), which the caller
  /// composes onto its pose in their order: a callback capturing the pose
  /// gave every agent a context each frame (perf).
  Map<int, JointValue>? _privateLooks(String agent, _Parts? parts) {
    final key = lowerName(agent);
    final posted = parts?.private ?? const {};
    var held = _privateHeld[key];
    // Every node rests until its look-ats post again below (by forEach
    // through a top-level function: perf, an iterator per agent a frame).
    held?.forEach(_restLook);
    if (posted.isNotEmpty) {
      held ??= _privateHeld[key] = {};
      // Each held value is the map's own, written in place once made
      // (perf: a value, a quaternion and a vector per look a frame).
      for (final j in posted.keys) {
        final entries = posted[j]!;
        final had = held[j];
        final m = finishMix(entries, _lookRest, const JointOps());
        if (had == null) {
          held[j] = JointValue(
            Quaternion.copy(m.rotation),
            Vector3.copy(m.translation),
          );
        } else if (!identical(had, m)) {
          had.rotation.setFrom(m.rotation);
          had.translation.setFrom(m.translation);
        }
      }
    }
    return held;
  }

  /// Whether private look [p] turns its host (a zero rotation leaves it).
  static bool _turns(JointValue p) {
    final r = p.rotation;
    return !(r.x == 0 && r.y == 0 && r.z == 0);
  }

  /// An agent's values of the frame ([evaluateValues]): its properties
  /// and Mover mixes, with its previous pose (an undriven agent's idle
  /// state as it stands).
  AgentState _finish(String agent, _Layer? layer) {
    final parts = layer?.parts();
    if (layer == null) {
      _valuesUndriven.add(agent);
      _heldByAgent.remove(agent);
      // Undriven again: every joint holds its current value, so the state
      // is the one the last undriven frame made (nothing wrote since).
      final c = _current[lowerName(agent)];
      if (c != null && identical(c._sk, _skeleton(agent)) && c.idle != null) {
        return c.idle!;
      }
    }
    final prev = _last[agent];
    final pose = prev?.pose ?? const <String, JointValue>{};
    final absolute = prev?.absolutePose ?? pose;
    // The state these values go into ([_withMoversOf] picks the same), its
    // own maps refilled on the first value (perf: two maps per agent a
    // frame; nothing keeps a state's maps past its frame).
    final target = _stateFor(agent);
    Map<String, Object?>? props, transient;
    final mixed = parts?.props;
    if (mixed != null && mixed.isNotEmpty) {
      for (var i = 0; i < mixed.length; i++) {
        final key = mixed[i].key, value = mixed[i].mixed;
        if (!value.hasMain) continue;
        if (key.startsWith(_textureMark)) {
          final colon = key.indexOf(':', _textureMark.length);
          final crc = key.substring(colon + 1);
          (textureValues[agent] ??= []).add(
            TextureValue(
              _Layer._textureNames[crc] ?? crc,
              int.parse(key.substring(_textureMark.length, colon)),
              value.main,
              value.coverage,
            ),
          );
          continue;
        }
        if (key.endsWith(_transientMark)) {
          final crc = _transientBase[key] ??= key.substring(
            0,
            key.length - _transientMark.length,
          );
          (transient ??= (target._ownTransient ??= KeptMap())
                ..clear())[_names[crc] ?? crc] =
              value.main;
        } else {
          (props ??= (target._ownProps ??= KeptMap())
                ..clear())[_names[key] ?? key] =
              value.main;
        }
      }
    }
    // Registered transient keys with no value this frame (no keys, or no
    // contribution): E keeps R's live value for them ([transientHeldOf]).
    _noteHeld(agent, parts?.heldSets, transient ?? const {});
    return _withMoversOf(
      pose,
      props ?? const {},
      absolute,
      transient ?? const {},
      agent,
      parts,
    );
  }

  /// An agent's pose of the frame ([evaluatePoses]) over its values [v].
  /// [hold]: the skeleton does not mix this frame
  /// ([EngineRules.skeletonsMixWhenDrawn]): joint 0 mixes, as the exe's
  /// root-only update does, unless [holdsRoot], and every other joint keeps
  /// its node as it stands (formats/s2/frame.md "Skeletons mix only for
  /// drawn agents"). [sk] is the agent's skeleton when the caller has it.
  AgentState _finishPose(
    String agent,
    _Layer? layer,
    AgentState v, {
    bool hold = false,
    SkeletonData? sk,
  }) {
    if (layer == null && identical(v, _current[lowerName(agent)]?.idle)) {
      return v;
    }
    sk ??= _skeleton(agent);
    final parts = layer?.parts();
    final Map<String, JointValue> pose, absolute;
    _Current? unique;
    if (sk == null) {
      pose = <String, JointValue>{};
      absolute = <String, JointValue>{};
    } else if (sk.uniqueNames) {
      // SklNode::Update: T += (v.T − T)·w from the current value, so a
      // joint no layer covers holds and a partly covered one blends from
      // where it was (see formats/telltale/visual/animation.md, "Blending").
      final current = unique = _current.putIfAbsent(
        lowerName(agent),
        _Current.new,
      )..bind(sk);
      final values = current.values;
      final js = parts?.joints;
      final f = _frame;
      final n = sk.joints.length;
      // The pose lists too are the agent's own, two of each, the one the
      // latest state does not hold (as the values below; perf: two new
      // lists per agent per frame).
      final posed = current.posedList(n), absolutes = current.absoluteList(n);
      final lastP = current.lastPosed, lastA = current.lastAbsolute;
      final kept = hold && lastP.length == n && lastA.length == n;
      final meshJoints = _meshJointsOf(agent, sk);
      for (var j = 0; j < n; j++) {
        // A joint the run-time skeleton leaves out stands at rest.
        final base = meshJoints != null && !meshJoints[j]
            ? sk.joints[j].rest
            : values[j] ?? sk.joints[j].rest;
        if (hold && (j > 0 || holdsRoot)) {
          posed[j] = kept ? lastP[j] : base;
          absolutes[j] = kept ? lastA[j] : base;
          continue;
        }
        if (js == null ||
            !js.has(j) ||
            (meshJoints != null && !meshJoints[j])) {
          posed[j] = absolutes[j] = values[j] = base;
          continue;
        }
        // The main mix once (finishMain), then the additive part (finishMix
        // is finishMain plus it). Out of the frame into the agent's own
        // values (_Current.mainA/B, posedA/B): the one of each pair the
        // latest state does not hold.
        f.mix(js, j);
        final main = ChoreEngine._finishMainSlot(f, base);
        final keptMain = main < 0
            ? base
            : f.store(
                main,
                identical(base, current.mainA[j])
                    ? current.mainB[j]
                    : current.mainA[j],
              );
        if (f.hasAdditive) {
          final ops = sk.jointOps[j];
          posed[j] = f.store(
            f.applyAdditive(
              main < 0 ? f.load(base) : main,
              f.additive,
              ops.scale,
              ops.adjust,
            ),
            current.posedOut(j),
          );
        } else {
          posed[j] = keptMain;
        }
        absolutes[j] = keptMain;
        values[j] = keptMain;
      }
      // A held skeleton's nodes keep the look-ats of their last mix.
      if ((hold ? null : _privateLooks(agent, parts)) case final held?) {
        // By forEach through a top-level function (perf: an iterator per
        // agent a frame).
        _lookPosed = posed;
        _lookKept = meshJoints;
        held.forEach(_turnPosed);
        _lookPosed = _lookKept = null;
      }
      if (hold) {
        current
          ..heldPosed = current.lastPosed
          ..heldAbsolute = current.lastAbsolute;
      }
      current
        ..lastPosed = posed
        ..lastAbsolute = absolutes;
      pose = current.mapOf(sk, posed);
      absolute = current.mapOf(sk, absolutes);
    } else {
      // The same by name (a skeleton with repeated joint names).
      final current = (_current.putIfAbsent(
        lowerName(agent),
        _Current.new,
      )..bind(null)).others;
      final p0 = <String, JointValue>{}, a0 = <String, JointValue>{};
      final js = parts?.joints;
      final f = _frame;
      final meshJoints = _meshJointsOf(agent, sk);
      for (final (j, joint) in sk.joints.indexed) {
        final base = meshJoints != null && !meshJoints[j]
            ? joint.rest
            : current[joint.name] ?? joint.rest;
        if (js == null ||
            !js.has(j) ||
            (meshJoints != null && !meshJoints[j])) {
          p0[joint.name] = a0[joint.name] = current[joint.name] = base;
          continue;
        }
        f.mix(js, j);
        final main = ChoreEngine._finishMainSlot(f, base);
        final keptMain = main < 0 ? base : f.toValue(main);
        if (f.hasAdditive) {
          final ops = sk.jointOps[j];
          p0[joint.name] = f.toValue(
            f.applyAdditive(
              main < 0 ? f.load(base) : main,
              f.additive,
              ops.scale,
              ops.adjust,
            ),
          );
        } else {
          p0[joint.name] = keptMain;
        }
        a0[joint.name] = current[joint.name] = keptMain;
      }
      if (_privateLooks(agent, parts) case final held?) {
        for (final MapEntry(key: j, value: p) in held.entries) {
          if (!_turns(p) || (meshJoints != null && !meshJoints[j])) continue;
          final name = sk.joints[j].name;
          if (p0[name] case final v?) p0[name] = ChoreEngine._compose(p, v);
        }
      }
      pose = p0;
      absolute = a0;
    }
    // Values made by this evaluation are this state's alone (no frame
    // before holds them): the pose goes in place. Another (an idle state
    // kept from frame to frame) is copied.
    final state = v._made == _evals
        ? (v
            .._pose = pose
            .._absolute = absolute)
        : ChoreEngine._withPose(v, pose, absolute);
    // An undriven pose over values a chore still drove is no idle state: a
    // chore killed between the two passes (Lua at the frame's script step,
    // after the values mixed) left its values in [v], transient keys
    // included, and the next undriven frame would apply them again (a
    // killed chore's `Runtime: Visible` false would show the agent again).
    unique?.idle = !hold && layer == null && _valuesUndriven.contains(agent)
        ? state
        : null;
    _last[agent] = state;
    return state;
  }

  /// Per joint of [sk], whether [agent]'s run-time skeleton keeps it
  /// ([EngineRules.skeletonsKeepMeshJoints]); null: every joint.
  List<bool>? _meshJointsOf(String agent, SkeletonData sk) {
    if (!rules.skeletonsKeepMeshJoints) return null;
    final a = slice.agent(agent);
    return a == null ? null : slice.meshJoints(a, sk);
  }

  /// [st] with the movers of [parts] (the Mover's mixers), updating the
  /// agent's mover rotation history.
  AgentState _withMovers(AgentState st, String agent, _Parts? parts) =>
      _withMoversOf(
        st.pose,
        st.properties,
        st.absolutePose,
        st.transientProperties,
        agent,
        parts,
      );

  /// [_withMovers] of a state's parts, made once (an intermediate state
  /// per agent a frame was garbage; perf).
  AgentState _withMoversOf(
    Map<String, JointValue> pose,
    Map<String, Object?> properties,
    Map<String, JointValue> absolutePose,
    Map<String, Object?> transientProperties,
    String agent,
    _Parts? parts,
  ) {
    final m = parts?.mover;
    final rel = parts?.relative;
    final tr = parts?.transient;
    final driven = m != null && m.hasMain;
    if (driven) {
      final q = m.main!.rotation;
      final key = lowerName(agent);
      final prev = _moverRotation[key];
      final gated = _gateRead.containsKey(key);
      if (gated) _gateMoverRotation[key] ??= (prev,);
      if (prev == null || m.coverage >= 0.99999) {
        // Last frame's list again while it holds the same bits: the history
        // lists are replaced, never written (perf: a list of four boxed
        // doubles per driven agent a frame). A gated agent's gets a new
        // one, apart from the gate's (snapshots keep them apart).
        if (prev == null || gated || !_sameRotation(prev, q)) {
          _moverRotation[key] = [q.x, q.y, q.z, q.w];
        }
      } else {
        _moverRotation[key] = qslerp(prev, [q.x, q.y, q.z, q.w], m.coverage);
      }
    }
    // Copied out of the frame's arena into one of the agent's two kept
    // states' own values.
    final s = _stateFor(agent);
    return s._refill(
      pose,
      properties,
      driven ? s._ownMover = _into(s._ownMover, m.main!) : null,
      driven ? m.coverage : 0,
      m != null && m.hasAdditive
          ? s._ownMoverAdditive = _into(s._ownMoverAdditive, m.additive!)
          : null,
      absolutePose,
      transientProperties,
      rel != null && rel.hasMain
          ? s._ownRelative = _into(s._ownRelative, rel.main!)
          : null,
      rel != null && rel.hasMain ? rel.coverage : 0,
      tr != null && tr.hasMain
          ? s._ownTransientMover = _into(s._ownTransientMover, tr.main!)
          : null,
      tr != null && tr.hasMain ? tr.coverage : 0,
      tr != null && tr.hasAdditive
          ? s._ownTransientAdditive = _into(
              s._ownTransientAdditive,
              tr.additive!,
            )
          : null,
    );
  }

  /// One of [agent]'s two kept states to write this evaluation's into: the
  /// one neither its last state nor its idle state holds (perf: a state
  /// per agent a frame). Nothing else keeps a state past its frame (the
  /// player hears movers and order only; snapshots copy).
  AgentState _stateFor(String agent) {
    final pair = _keptStates[agent] ??= [_blankState(), _blankState()];
    final last = _last[agent], idle = _current[lowerName(agent)]?.idle;
    // By index (perf: an iterator per agent a frame).
    for (var i = 0; i < 2; i++) {
      final s = pair[i];
      if (!identical(s, last) && !identical(s, idle)) return s.._made = _evals;
    }
    return _blankState().._made = _evals;
  }

  static AgentState _blankState() => AgentState.of(
    const {},
    const {},
    null,
    0,
    null,
    const {},
    const {},
    null,
    0,
    null,
    0,
    null,
  );

  /// The transient (0x100000) kind-5 values of [ai]'s resources by key crc:
  /// AddAnimation registers each at Play, a value with no keys included,
  /// whatever its block; values the resource drops (group include without
  /// the non-skeletal pref; 0x400000 under mFlags & 1) are left out. Fixed
  /// per instance (see formats/telltale/engine-api/properties.md, "Every
  /// transient value of a playing chore holds its E key").
  Set<String> _transientKeys(ChoreAgentInst ai) {
    // alloc: once per chore agent instance
    final l = (ai.lookups ??= _Lookups()) as _Lookups;
    return l.transientKeys ??= _newTransientKeys(ai);
  }

  // The miss path apart, as [_newAnimatedJoints].
  Set<String> _newTransientKeys(ChoreAgentInst ai) {
    final out = <String>{};
    final agentDrops = ai.agent.flags & 1 != 0;
    for (final b in ai.bindings) {
      final r = b.resource;
      if (r.groupInclude.isNotEmpty &&
          !groupFilterIncludesNonSkeleton &&
          ai.agent.flags & 2 == 0) {
        continue;
      }
      for (final c in r.controlList) {
        if (c.disabled || c.kind != _kindProperty || c.flags & 0x100000 == 0) {
          continue;
        }
        if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
          continue;
        }
        out.add(_name(c));
      }
    }
    return out;
  }

  /// The kind-5 transient (0x100000) keys AddAnimation registers
  /// for [ai] when its chore plays, by name.
  Set<String> transientKeysOf(ChoreAgentInst ai) => _transientKeys(ai);

  /// Per skeleton joint, whether [clip]'s pose or additive layer (as bound,
  /// mirrored joints by name) animates it; cached per clip and skeleton.
  List<bool> _animatedJoints(
    Clip clip,
    SkeletonData sk,
    List<ClipJoint> pose,
    List<ClipJoint> add,
  ) => (_animatedOf[clip] ??= {})[sk] ??= _newAnimatedJoints(sk, pose, add);

  // The miss path apart: an inline closure capturing locals gives the
  // caller a context on every call, hits included (perf).
  static List<bool> _newAnimatedJoints(
    SkeletonData sk,
    List<ClipJoint> pose,
    List<ClipJoint> add,
  ) {
    final out = List<bool>.filled(sk.joints.length, false);
    for (final cj in [...pose, ...add]) {
      if (cj.joint >= 0 && cj.joint < out.length) out[cj.joint] = true;
    }
    return out;
  }

  /// The agent's registered transient keys with no value this frame, by
  /// name: while a registered key's mixed contribution is 0, the frame's
  /// apply writes R's live value into E, so the E key stays and its removal
  /// at the chore's end fires the callbacks (see
  /// formats/telltale/engine-api/properties.md, "Every transient value of a
  /// playing chore holds its E key"). Valid until the next [evaluateValues].
  Set<String> transientHeldOf(String agent) => _heldByAgent[agent] ?? const {};

  void _noteHeld(
    String agent,
    List<Set<String>>? sets,
    Map<String, Object?> transient,
  ) {
    // By index over each set's kept list, into the agent's kept set
    // (perf: two iterators per set and a set grown from empty, per agent a
    // frame).
    Set<String>? held;
    if (sets != null) {
      for (var i = 0; i < sets.length; i++) {
        final set = sets[i];
        final keys = _heldLists[set] ??= set.toList(growable: false);
        for (var k = 0; k < keys.length; k++) {
          final crc = keys[k];
          final name = _names[crc] ?? crc;
          if (transient.containsKey(name)) continue;
          held ??= (_heldPool[agent] ??= KeptSet<String>())..clear();
          held.add(name);
        }
      }
      if (_heldLists.length > 4096) _heldLists.clear();
    }
    if (held == null) {
      _heldByAgent.remove(agent);
    } else {
      _heldByAgent[agent] = held;
    }
  }
}

/// Whether [l] holds [q]'s components bit for bit (a sign of zero counts).
bool _sameRotation(List<double> l, Quaternion q) =>
    _sameBits(l[0], q.x) &&
    _sameBits(l[1], q.y) &&
    _sameBits(l[2], q.z) &&
    _sameBits(l[3], q.w);

bool _sameBits(double a, double b) => a == b && a.isNegative == b.isNegative;

/// [v]'s values in [own] (made the first time): a kept state's own copy.
JointValue _into(JointValue? own, JointValue v) {
  final o = own ?? JointValue(Quaternion(0, 0, 0, 0), Vector3.zero());
  o.rotation.setFrom(v.rotation);
  o.translation.setFrom(v.translation);
  return o;
}

void _restLook(int j, JointValue v) {
  v.rotation.setValues(0, 0, 0, 1);
  v.translation.setZero();
}

/// A private look node's rest value, the base its look-ats blend from
/// (never written: [finishMix] returns it unchanged at most).
final _lookRest = JointValue.identity();

/// [ChoreEngineFinish._finishPose]'s pose list while its held looks turn
/// it.
List<JointValue>? _lookPosed;

/// The agent's [ChoreEngineFinish._meshJointsOf] while its held looks turn
/// [_lookPosed]: a joint it leaves out takes no look either.
List<bool>? _lookKept;

void _turnPosed(int j, JointValue p) {
  final posed = _lookPosed!;
  final kept = _lookKept;
  if (kept != null && !kept[j]) return;
  if (ChoreEngineFinish._turns(p)) {
    posed[j] = ChoreEngine._compose(p, posed[j]);
  }
}
