part of 'engine.dart';

extension ChoreEngineFinish on ChoreEngine {
  /// The private look-at nodes of [slot]'s agent onto its posed joints: node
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
  Map<int, JointValue>? _privateLooks(_AgentSlot slot, _Parts? parts) {
    final key = slot.lower;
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
  AgentState _finish(_AgentSlot slot, _Layer? layer) {
    final agent = slot.name;
    final parts = layer?.parts();
    if (layer == null) {
      _valuesUndriven.add(agent);
      _heldByAgent.remove(agent);
      // Undriven again: every joint holds its current value, so the state
      // is the one the last undriven frame made (nothing wrote since).
      final c = _currentOf(slot);
      if (c != null && identical(c._sk, _skeletonOf(slot)) && c.idle != null) {
        return c.idle!;
      }
    }
    final prev = slot.last;
    final pose = prev?.pose ?? const <String, JointValue>{};
    final absolute = prev?.absolutePose ?? pose;
    // The state these values go into ([_withMoversOf] picks the same), its
    // own maps refilled on the first value (perf: two maps per agent a
    // frame; nothing keeps a state's maps past its frame).
    final target = _stateFor(slot);
    if (layer == null) {
      _readProps = _readTransient = null;
    } else {
      _readValues(slot, target);
    }
    final props = _readProps, transient = _readTransient;
    // Registered transient keys with no value this frame (no keys, or no
    // contribution): E keeps R's live value for them ([transientHeldOf]).
    _noteHeld(agent, parts?.heldSets, transient ?? const {});
    return _withMoversOf(
      pose,
      props ?? const {},
      absolute,
      transient ?? const {},
      slot,
    );
  }

  /// An agent's pose of the frame ([evaluatePoses]) over its values [v].
  /// Writes the agent's finish into its records for the next run of the pose
  /// store. Returns the state over its pose views.
  /// [hold]: the skeleton does not mix this frame
  /// ([EngineRules.skeletonsMixWhenDrawn]): joint 0 mixes, as the exe's
  /// root-only update does, unless [holdsRoot], and every other joint keeps
  /// its node as it stands (formats/s2/frame.md "Skeletons mix only for
  /// drawn agents"). [sk] is the agent's skeleton when the caller has it.
  AgentState _finishPose(
    _AgentSlot slot,
    _Layer? layer,
    AgentState v, {
    bool hold = false,
    SkeletonData? sk,
  }) {
    final agent = slot.name;
    final had = _currentOf(slot), e = had?.entity;
    // An agent whose records of the last frame are kept is driven as one
    // with a layer.
    final kept =
        e != null &&
        e.id >= 0 &&
        identical(e.store, _posesOrNull) &&
        _kept(poses.opsPeek(e.id));
    if (layer == null && !kept && identical(v, had?.idle)) {
      return v;
    }
    sk ??= _skeletonOf(slot);
    final parts = layer?.parts();
    final Map<String, JointValue> pose, absolute;
    _Current? unique;
    if (sk == null) {
      pose = <String, JointValue>{};
      absolute = <String, JointValue>{};
    } else {
      // SklNode::Update: T += (v.T − T)·w from the current value, so a
      // joint no layer covers holds and a partly covered one blends from
      // where it was (see formats/telltale/visual/animation.md, "Blending").
      // The pose system mixes the joints. The views of the ranges are the
      // agent's own, two of each kind, the one that the latest state does
      // not hold.
      final current = _currentFor(slot);
      if (sk.uniqueNames) unique = current;
      current.bind(sk.uniqueNames ? sk : null);
      final store = poses;
      store.place(current.entity);
      current.bindSlots(store, sk);
      final ops = store.opsOf(current.entity.id);
      final joints = parts == null || parts.joints < 0 ? -1 : parts.joints;
      if (layer != null || kept) {
        if (routeCheck && layer != null) _checkRouted(ops, agent);
        ops.noteRouted(_route.version, joints);
      }
      final meshJoints = _slotMeshJoints(slot, sk);
      final lastP = current.lastPosed, lastA = current.lastAbsolute;
      final rp = current.posedRange, ra = current.absoluteRange;
      final holds = hold && sk.uniqueNames;
      // A held skeleton's nodes keep the look-ats of their last mix.
      final looks = holds ? null : _privateLooks(slot, parts);
      if (looks != null) {
        _lookOps = ops;
        _lookKept = meshJoints;
        looks.forEach(_lookRecord);
        _lookOps = null;
        _lookKept = null;
      }
      ops.writeFinish(
        kept ? ops.agentLayer : joints,
        rp,
        ra,
        lastP == null ? -1 : lastP.range,
        lastA == null ? -1 : lastA.range,
        (holds ? finishHold : 0) | (holds && holdsRoot ? finishHoldsRoot : 0),
        meshJoints == null ? -1 : store.assets.mesh(meshJoints),
      );
      if (!current.pending) {
        current.pending = true;
        _pending.add(current);
      }
      if (holds) {
        current
          ..heldPosed = lastP
          ..heldAbsolute = lastA
          ..heldStatePosed = current.statePosed
          ..heldStateAbsolute = current.stateAbsolute;
      }
      final posed = current.views[rp], absolutes = current.views[2 + ra];
      current
        ..lastPosed = posed
        ..lastAbsolute = absolutes
        ..statePosed = posed
        ..stateAbsolute = absolutes;
      pose = posed;
      absolute = absolutes;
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
    unique?.idle =
        !hold && layer == null && !kept && _valuesUndriven.contains(agent)
        ? state
        : null;
    _setLast(slot, state);
    return state;
  }

  /// Per joint of [sk], whether [agent]'s run-time skeleton keeps it
  /// ([EngineRules.skeletonsKeepMeshJoints]); null: every joint.
  List<bool>? _meshJointsOf(String agent, SkeletonData sk) {
    if (!rules.skeletonsKeepMeshJoints) return null;
    final a = slice.agent(agent);
    return a == null ? null : slice.meshJoints(a, sk);
  }

  /// [st] with the movers of [slot]'s last value mix (the Mover's mixers),
  /// updating the agent's mover rotation history.
  AgentState _withMovers(AgentState st, _AgentSlot slot) => _withMoversOf(
    st.pose,
    st.properties,
    st.absolutePose,
    st.transientProperties,
    slot,
  );

  /// [_withMovers] of a state's parts, made once (an intermediate state
  /// per agent a frame was garbage; perf).
  AgentState _withMoversOf(
    Map<String, JointValue> pose,
    Map<String, Object?> properties,
    Map<String, JointValue> absolutePose,
    Map<String, Object?> transientProperties,
    _AgentSlot slot,
  ) {
    final at = _moversAt(slot);
    final d = at < 0 ? _noMovers : poses.tables.valueOut.outData;
    // The heads of the absolute, relative and transient mixers' parts, each
    // with its main and additive value after it.
    final ma = at < 0 ? 0 : at, ra = ma + 3 * valueWords;
    final ta = ra + 3 * valueWords;
    final mf = at < 0 ? 0 : d[ma + 1].toInt();
    final rf = at < 0 ? 0 : d[ra + 1].toInt();
    final tf = at < 0 ? 0 : d[ta + 1].toInt();
    final driven = mf & outMain != 0;
    if (driven) {
      final q = ma + valueWords + 1;
      final key = slot.lower;
      final prev = _moverRotation[key];
      final gated = _gateRead.containsKey(key);
      if (gated) _gateMoverRotation[key] ??= (prev,);
      final coverage = d[ma + 2];
      if (prev == null || coverage >= 0.99999) {
        // Last frame's list again while it holds the same bits: the history
        // lists are replaced, never written (perf: a list of four boxed
        // doubles per driven agent a frame). A gated agent's gets a new
        // one, apart from the gate's (snapshots keep them apart).
        if (prev == null || gated || !_sameRotationAt(prev, d, q)) {
          _moverRotation[key] = [d[q], d[q + 1], d[q + 2], d[q + 3]];
        }
      } else {
        _moverRotation[key] = qslerp(prev, [
          d[q],
          d[q + 1],
          d[q + 2],
          d[q + 3],
        ], coverage);
      }
    }
    // Copied out of the store into one of the agent's two kept states' own
    // values.
    final s = _stateFor(slot);
    return s._refill(
      pose,
      properties,
      driven ? s._ownMover = _intoAt(s._ownMover, d, ma + valueWords) : null,
      driven ? d[ma + 2] : 0,
      mf & outAdditive != 0
          ? s._ownMoverAdditive = _intoAt(
              s._ownMoverAdditive,
              d,
              ma + 2 * valueWords,
            )
          : null,
      absolutePose,
      transientProperties,
      rf & outMain != 0
          ? s._ownRelative = _intoAt(s._ownRelative, d, ra + valueWords)
          : null,
      rf & outMain != 0 ? d[ra + 2] : 0,
      tf & outMain != 0
          ? s._ownTransientMover = _intoAt(
              s._ownTransientMover,
              d,
              ta + valueWords,
            )
          : null,
      tf & outMain != 0 ? d[ta + 2] : 0,
      tf & outAdditive != 0
          ? s._ownTransientAdditive = _intoAt(
              s._ownTransientAdditive,
              d,
              ta + 2 * valueWords,
            )
          : null,
    );
  }

  /// One of [agent]'s two kept states to write this evaluation's into: the
  /// one neither its last state nor its idle state holds (perf: a state
  /// per agent a frame). Nothing else keeps a state past its frame (the
  /// player hears movers and order only; snapshots copy).
  AgentState _stateFor(_AgentSlot slot) {
    final a = slot.keptA ??= _blankState(), b = slot.keptB ??= _blankState();
    final last = slot.last, idle = _currentOf(slot)?.idle;
    if (!identical(a, last) && !identical(a, idle)) return a.._made = _evals;
    if (!identical(b, last) && !identical(b, idle)) return b.._made = _evals;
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

  /// Holds the transient keys of the chore that [b] nests while [b] gives
  /// nothing. The keys are registered at the play of the root chore and stay
  /// until it goes. The bottle of Ep101's `cs_fancyPotion_7`
  /// takes its Location Info again at the end of the chore, from a key that
  /// an earlier cut of the master cut registered [ORACLE ep101 Backstage
  /// cs_fancyPotion_7].
  void _holdNested(
    ChoreAgentInst ai,
    ResourceBinding b,
    _Layer layer,
    bool agentDrops,
  ) {
    final sets = b.nestedKeys ??= _newNestedKeys(ai, b, agentDrops);
    for (var i = 0; i < sets.length; i++) {
      layer.addHeld(sets[i]);
    }
  }

  // alloc-cold: once per nested chore of an instance
  List<Set<String>> _newNestedKeys(
    ChoreAgentInst ai,
    ResourceBinding b,
    bool agentDrops,
  ) {
    final r = b.resource, out = <Set<String>>[];
    if (r.groupInclude.isNotEmpty &&
        !groupFilterIncludesNonSkeleton &&
        ai.agent.flags & 2 == 0) {
      return out;
    }
    final dropLocation = agentDrops || r.flags & 1 != 0;
    for (final n in b.nested!.agents) {
      final keys = {
        for (final k in _transientKeys(n))
          if (!dropLocation || !_isLocationKey(k)) k,
      };
      if (keys.isNotEmpty) out.add(keys);
      for (final nb in n.bindings) {
        if (nb.nested == null) continue;
        for (final keys in _newNestedKeys(n, nb, n.agent.flags & 1 != 0)) {
          final kept = {
            for (final k in keys)
              if (!dropLocation || !_isLocationKey(k)) k,
          };
          if (kept.isNotEmpty) out.add(kept);
        }
      }
    }
    return out;
  }

  /// Whether [key] is the Location Info key by its name or its Symbol, which
  /// stands for a name that the data does not resolve.
  bool _isLocationKey(String key) =>
      key.startsWith(_locationKey) || key == ChoreEngine._locationInfo;

  /// The kind-5 transient (0x100000) keys AddAnimation registers
  /// for [ai] when its chore plays, by name.
  Set<String> transientKeysOf(ChoreAgentInst ai) => _transientKeys(ai);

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

/// Whether [l] holds the rotation of [d] from [at] bit for bit (a sign of
/// zero counts).
bool _sameRotationAt(List<double> l, Float64List d, int at) =>
    _sameBits(l[0], d[at]) &&
    _sameBits(l[1], d[at + 1]) &&
    _sameBits(l[2], d[at + 2]) &&
    _sameBits(l[3], d[at + 3]);

bool _sameBits(double a, double b) => a == b && a.isNegative == b.isNegative;

/// The joint value of an output record of the value mix at [at] in [own],
/// a kept state's own copy, which the first call makes.
JointValue _intoAt(JointValue? own, Float64List d, int at) {
  final o = own ?? JointValue(Quaternion(0, 0, 0, 0), Vector3.zero());
  o.rotation.setValues(d[at + 1], d[at + 2], d[at + 3], d[at + 4]);
  o.translation.setValues(d[at + 5], d[at + 6], d[at + 7]);
  return o;
}

/// The outputs of an agent without Mover records.
final _noMovers = Float64List(0);

void _restLook(int j, JointValue v) {
  v.rotation.setValues(0, 0, 0, 1);
  v.translation.setZero();
}

/// A private look node's rest value, the base its look-ats blend from
/// (never written: [finishMix] returns it unchanged at most).
final _lookRest = JointValue.identity();

/// The records that [ChoreEngineFinish._finishPose]'s private looks go to
/// while it writes them.
PoseOps? _lookOps;

/// The agent's [ChoreEngineFinish._meshJointsOf] while its private looks are
/// written. A joint that it leaves out takes no look either.
List<bool>? _lookKept;

void _lookRecord(int j, JointValue p) {
  final kept = _lookKept;
  if (kept != null && !kept[j]) return;
  if (ChoreEngineFinish._turns(p)) _lookOps!.writeLook(j, p);
}
